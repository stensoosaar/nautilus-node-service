//
//  NodeClient.swift
//
//  The client behind `nt status`, `nt watch`, `nt start` and `nt stop`: one connection per call, plain text.
//  What comes back is text for a terminal; the generated message types stay inside this target.
//

import Foundation
import GRPCCore
import GRPCNIOTransportHTTP2
import NautilusTrader

public struct NodeClient: Sendable {
	public let address: NodeAddress

	/// How long `status` and `stop` wait for an answer before giving up (`watch` has no limit).
	public static let answerTimeout: Duration = .seconds(10)

	public init(address: NodeAddress) { self.address = address }

	private static var answerOptions: CallOptions {
		var options = CallOptions.defaults
		options.timeout = answerTimeout
		return options
	}

	/// The node's state now, as a report.
	public func status() async throws -> String {
		try await withClient { client in
			Report.snapshot(try await Nt_Control.Client(wrapping: client).status(Nt_StatusRequest(), options: Self.answerOptions))
		}
	}

	/// The node's state in a few lines: node and trading state, strategies, counts of positions and orders.
	public func summary() async throws -> String {
		try await withClient { client in
			Report.summary(try await Nt_Control.Client(wrapping: client).status(Nt_StatusRequest(), options: Self.answerOptions))
		}
	}

	/// Calls `onText` with the snapshot, then with each event, until the node stops or the
	/// connection ends. Throws when the service disconnects a watcher that cannot keep up
	/// (`RPCError` with code `resourceExhausted`).
	public func watch(onText: @escaping @Sendable (String) -> Void) async throws {
		try await withClient { client in
			try await Nt_Control.Client(wrapping: client).watch(Nt_WatchRequest()) { response in
				for try await item in response.messages { onText(Report.item(item)) }
			}
		}
	}

	/// An account's equity curve so far and its closed trades, rebuilt as the node has them (the library's `EquityCurve`):
	/// each trade from its fills and instrument (tearsheet-design decision 11). A watch's `equity` events after its
	/// `sequence` continue it. Throws `RPCError` `notFound` for an account the node does not have.
	public func equityCurve(account: AccountId) async throws -> EquityCurve {
		let reply = try await withClient { client in
			try await Nt_Control.Client(wrapping: client).equityCurve(
				Nt_EquityCurveRequest.with { $0.account = account.rawValue }, options: Self.answerOptions)
		}
		return try Self.equityCurve(from: reply)
	}

	/// The library's `EquityCurve` from the service's reply. A point from a node that sent no JSON is read from its text
	/// fields (its currencies' precision taken as 2).
	static func equityCurve(from reply: Nt_EquityCurveReply) throws -> EquityCurve {
		let decoder = JSONDecoder()
		func decode<T: Decodable>(_ type: T.Type, _ text: String) throws -> T { try decoder.decode(T.self, from: Data(text.utf8)) }
		let account = AccountId(rawValue: reply.account)
		let instruments = try reply.instrumentsJson.map { try decode(AnyInstrument.self, $0) }
		let byId = Dictionary(instruments.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
		let points = try reply.points.map { point -> EquityUpdate in
			if !point.updateJson.isEmpty { return try decode(EquityUpdate.self, point.updateJson) }
			func money(_ amount: String, _ code: String) -> Money? {
				Decimal(string: amount).map { Money($0, Currency(code: code, precision: 2)) }
			}
			let quality: ValuationQuality = point.quality == "unpriced" ? .unpriced : (point.quality == "stale" ? .stale : .fresh)
			return EquityUpdate(accountId: account, tsEvent: point.tsEvent, equity: money(point.equity, point.currency),
								byCurrency: point.byCurrency.compactMap { money($0.amount, $0.currency) }, quality: quality)
		}
		let trades = try reply.trades.map { trade -> Position in
			guard let id = InstrumentId(trade.instrument), let instrument = byId[id] else {
				throw NodeClientError("the node sent no instrument \(trade.instrument) for trade \(trade.positionID)")
			}
			let fills = try trade.fillsJson.map { try decode(OrderFilled.self, $0) }
			let mark = trade.markJson.isEmpty ? nil : try decode(PositionMark.self, trade.markJson)
			return try Position(restoring: PositionId(rawValue: trade.positionID), instrument: instrument, fills: fills,
								cycle: Int(trade.cycle), mark: mark)
		}
		return EquityCurve(accountId: account, sequence: reply.sequence, points: points, closedTrades: trades,
						   instruments: instruments)
	}

	/// One account's watch, as values for a monitor (the tearsheet's live half, T1): `started` when the watch starts and
	/// after a resync, then each equity point pushed and each closed position of the account, in order. A monitor asks for
	/// the curve (`equityCurve(account:)`) at `started` and after `positionClosed`, and applies the points whose
	/// sequence is above the curve's. The stream ends with an error when the node disconnects a watcher that cannot keep
	/// up, as `watch(onText:)`.
	public func accountWatch(_ account: AccountId) -> AsyncThrowingStream<AccountWatchItem, any Error> {
		let (stream, continuation) = AsyncThrowingStream<AccountWatchItem, any Error>.makeStream()
		let task = Task {
			do {
				try await withClient { client in
					try await Nt_Control.Client(wrapping: client).watch(Nt_WatchRequest()) { response in
						for try await item in response.messages {
							if let mine = try Self.accountItem(item, account: account) { continuation.yield(mine) }
						}
					}
				}
				continuation.finish()
			} catch {
				continuation.finish(throwing: error)
			}
		}
		continuation.onTermination = { _ in task.cancel() }
		return stream
	}

	/// What a watch item means for `account`'s monitor; nil for the items about something else.
	static func accountItem(_ item: Nt_WatchItem, account: AccountId) throws -> AccountWatchItem? {
		switch item.item {
		case .snapshot(let snapshot)?:
			return .started(sequence: snapshot.sequence, resync: item.resync)
		case .event(let event)? where event.account == account.rawValue:
			switch event.kind {
			case "equity":
				let update = try JSONDecoder().decode(EquityUpdate.self, from: Data(event.payloadJson.utf8))
				return .equity(update, sequence: event.sequence)
			case "position" where event.positionKind == "closed":
				return .positionClosed(sequence: event.sequence)
			default:
				return nil
			}
		default:
			return nil
		}
	}

	/// Asks the node to stop; the answer says whether the request was accepted.
	public func stop(postStopDelay: Duration? = nil) async throws -> String {
		var request = Nt_StopRequest()
		if let postStopDelay {
			let parts = postStopDelay.components
			request.postStopDelayMs = UInt32(clamping: parts.seconds * 1_000 + parts.attoseconds / 1_000_000_000_000_000)
		}
		let reply = try await withClient { [request] client in
			try await Nt_Control.Client(wrapping: client).stop(request, options: Self.answerOptions)
		}
		return reply.accepted ? "stop accepted" : "stop not accepted: \(reply.reason)"
	}

	private func withClient<Result: Sendable>(
		_ body: (GRPCClient<HTTP2ClientTransport.Posix>) async throws -> Result
	) async throws -> Result {
		let target: any ResolvableTarget
		switch address {
		case .tcp(let host, let port):
			target = host.contains(":") ? .ipv6(address: host, port: port) : .ipv4(address: host, port: port)
		case .unixSocket(let path):
			target = .unixDomainSocket(path: path)
		}
		return try await withGRPCClient(transport: .http2NIOPosix(target: target, transportSecurity: .plaintext)) { client in
			try await body(client)
		}
	}
}

/// What an account's watch reports (`NodeClient.accountWatch`).
public enum AccountWatchItem: Sendable, Equatable {
	/// The watch started (or restarted after the node resynced it): what came before `sequence` is in a curve asked for now.
	case started(sequence: UInt64, resync: Bool)
	/// An equity point of the account, pushed.
	case equity(EquityUpdate, sequence: UInt64)
	/// A position of the account closed (a flip too): its trade is in the curve asked for now.
	case positionClosed(sequence: UInt64)
}

/// What a client could not make of a node's answer.
public struct NodeClientError: Error, CustomStringConvertible, Sendable {
	public let description: String
	public init(_ description: String) { self.description = description }
}
