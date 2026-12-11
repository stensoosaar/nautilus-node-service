//
//  ControlServiceTests.swift
//
//  The control service against a live kernel (a `LiveClock`, no clients, no strategies) over the
//  in-process transport: the same service code and generated client as over a socket, without a
//  port. Events are made with engine errors, which pass through the kernel like any other.
//

import Foundation
import GRPCCore
import GRPCInProcessTransport
import NautilusTrader
import NautilusTraderControl
import Testing
@testable import NodeService

private func waitUntil(_ condition: @Sendable () async -> Bool) async -> Bool {
	for _ in 0..<600 {
		if await condition() { return true }
		try? await Task.sleep(for: .milliseconds(5))
	}
	return await condition()
}

private func errorInput(_ message: String) -> KernelInput {
	.engineError(EngineError(component: "Test", message: message, tsEvent: 1))
}

/// Runs `body` with a started node and a connected client; stops the node afterwards.
private func withNode(
	policy: WatchPolicy = WatchPolicy(),
	info: NodeInfo? = nil,
	universe: [InstrumentId] = [],
	_ body: @Sendable (Kernel, Nt_Control.Client<InProcessTransport.Client>) async throws -> Void
) async throws {
	let kernel = try Kernel(config: KernelConfig(traderId: "TESTER-001"), clock: LiveClock())
	await kernel.add(universe: universe.map(equity))
	let loop = Task { await kernel.run() }
	#expect(await waitUntil { await kernel.nodeState == .running })

	let transport = InProcessTransport()
	do {
		try await withGRPCServer(
			transport: transport.server,
			services: [ControlService(control: NodeControl(kernel: kernel, info: info), policy: policy)]
		) { _ in
			try await withGRPCClient(transport: transport.client) { client in
				try await body(kernel, Nt_Control.Client(wrapping: client))
			}
		}
	} catch {
		kernel.stop(postStopDelay: .milliseconds(100))
		await loop.value
		throw error
	}
	kernel.stop(postStopDelay: .milliseconds(100))
	await loop.value
}

/// An equity with the id's identity and a cent tick: enough for the kernel's universe.
private func equity(_ id: InstrumentId) -> AnyInstrument {
	let currency = Currency(code: id.quote ?? "USD", precision: 2)
	return .equity(Equity(spec: InstrumentSpec(
		id: id, rawSymbol: id.symbol, assetClass: .equity, instrumentClass: .spot, quoteCurrency: currency, baseCurrency: nil,
		settlementCurrency: currency, isInverse: false, pricePrecision: 2, sizePrecision: 0,
		priceIncrement: Price(Decimal(string: "0.01")!, precision: 2), sizeIncrement: Quantity(1, precision: 0), multiplier: 1)))
}

@Suite("Event mapping")
struct EventMappingTests {

	@Test func anAdapterStatusBecomesAConnectionEvent() {
		let status = AdapterStatus(source: "IB", link: "broker", kind: "reconnected", tsEvent: 9)
		let event = Mapping.makeEvent(NodeEvent(sequence: 4, tsEvent: 9, payload: .adapterStatus(status)))
		#expect(event.kind == "connection")
		#expect(event.subject == "IB.broker")
		#expect(event.text == "IB broker: reconnected")
		#expect(event.sequence == 4)
		#expect(event.payloadJson.contains("\"kind\":\"reconnected\""))
	}

	@Test func anEquityUpdateBecomesAnEquityEvent() {
		let update = EquityUpdate(accountId: "XNAS-001", tsEvent: 1_765_000_000_000_000_000, equity: Money(100_123.45, .USD),
								  byCurrency: [Money(100_123.45, .USD)], quality: .stale)
		let event = Mapping.makeEvent(NodeEvent(sequence: 7, tsEvent: 1, payload: .equity(update)))
		#expect(event.kind == "equity" && event.subject == "XNAS-001")
		#expect(event.text == "XNAS-001 2025-12-06T05:46:40Z: equity 100123.45 USD (stale)")
		#expect(event.payloadJson.contains("\"accountId\":\"XNAS-001\""))
	}

	@Test func anEquityCurveMapsItsPointsAndClosedTrades() {
		let point = EquityUpdate(accountId: "XNAS-001", tsEvent: 5, equity: nil,
								 byCurrency: [Money(10, .EUR), Money(20, .USD)], quality: .fresh)
		let reply = Mapping.makeEquityCurve(EquityCurve(accountId: "XNAS-001", sequence: 42, points: [point], closedTrades: []))
		#expect(reply.account == "XNAS-001" && reply.sequence == 42)
		#expect(reply.points.count == 1 && reply.points[0].equity.isEmpty)
		#expect(reply.points[0].byCurrency.map(\.currency) == ["EUR", "USD"] && reply.points[0].quality == "fresh")
		#expect(reply.closedTrades.isEmpty)
	}

	@Test func theDetailFollowsInBrackets() {
		let status = AdapterStatus(source: "IB", link: "marketData", kind: "lost", detail: "connection closed", tsEvent: 1)
		let event = Mapping.makeEvent(NodeEvent(sequence: 1, tsEvent: 1, payload: .adapterStatus(status)))
		#expect(event.text == "IB marketData: lost (connection closed)")
	}
}

@Suite("Control service")
struct ControlServiceTests {

	@Test(.timeLimit(.minutes(1)))
	func statusReportsTheRunningNode() async throws {
		try await withNode { _, control in
			let snapshot = try await control.status(Nt_StatusRequest())
			#expect(snapshot.nodeState == "running")
			#expect(snapshot.accounts.isEmpty)
			#expect(snapshot.positions.isEmpty)
			#expect(snapshot.orders.isEmpty)
			// A host that said nothing: no info, and no universe loaded.
			#expect(!snapshot.hasInfo)
			#expect(snapshot.universe.isEmpty)
		}
	}

	@Test(.timeLimit(.minutes(1)))
	func anAccountTheNodeDoesNotHaveIsNotFound() async throws {
		try await withNode { _, control in
			do {
				_ = try await control.equityCurve(Nt_EquityCurveRequest.with { $0.account = "NOPE-001" })
				Issue.record("an unknown account answered")
			} catch let error as RPCError {
				#expect(error.code == .notFound)
			}
		}
	}

	@Test(.timeLimit(.minutes(1)))
	func statusAndWatchCarryWhatTheNodeIsAndItsUniverse() async throws {
		let info = NodeInfo(runType: "paper", strategy: "ema-pivot", parameters: ["fast": "12"], universe: "four",
							startedNs: 1_765_000_000_000_000_000)
		let universe = [InstrumentId("XNAS:MU.USD")!, InstrumentId("XNAS:AAPL.USD")!]
		try await withNode(info: info, universe: universe) { _, control in
			let snapshot = try await control.status(Nt_StatusRequest())
			#expect(snapshot.universe == ["XNAS:AAPL.USD", "XNAS:MU.USD"])
			#expect(snapshot.info.runType == "paper" && snapshot.info.strategy == "ema-pivot")
			#expect(snapshot.info.parameters == ["fast": "12"] && snapshot.info.universe == "four")
			#expect(snapshot.info.startedNs == 1_765_000_000_000_000_000)
			try await control.watch(Nt_WatchRequest()) { response in
				var iterator = response.messages.makeAsyncIterator()
				guard case .snapshot(let first)? = try await iterator.next()?.item else {
					Issue.record("the first item is not a snapshot")
					return
				}
				#expect(first.info.strategy == "ema-pivot" && first.universe.count == 2)
			}
		}
	}

	@Test(.timeLimit(.minutes(1)))
	func aWatchStartsWithTheSnapshotAndFollowsTheEvents() async throws {
		try await withNode { kernel, control in
			try await control.watch(Nt_WatchRequest()) { response in
				var iterator = response.messages.makeAsyncIterator()

				guard case .snapshot(let snapshot)? = try await iterator.next()?.item else {
					Issue.record("the first item is not a snapshot")
					return
				}
				#expect(snapshot.nodeState == "running")

				kernel.inbox.send(errorInput("hello"))
				guard case .event(let event)? = try await iterator.next()?.item else {
					Issue.record("no event after the snapshot")
					return
				}
				#expect(event.sequence == snapshot.sequence + 1)
				#expect(event.kind == "error")
				#expect(event.text.contains("hello"))
			}
		}
	}

	@Test(.timeLimit(.minutes(1)))
	func stopIsAcceptedAndTheWatchEndsWhenTheNodeHasStopped() async throws {
		try await withNode { _, control in
			try await control.watch(Nt_WatchRequest()) { response in
				var iterator = response.messages.makeAsyncIterator()
				_ = try await iterator.next()   // the snapshot

				let reply = try await control.stop(Nt_StopRequest.with { $0.postStopDelayMs = 100 })
				#expect(reply.accepted)

				var states: [String] = []
				while let item = try await iterator.next() {
					if case .event(let event)? = item.item, event.kind == "node_state" { states.append(event.text) }
				}
				#expect(states.last?.contains("stopped") == true)
			}

			let again = try await control.stop(Nt_StopRequest())
			#expect(!again.accepted)
			#expect(!again.reason.isEmpty)
		}
	}

	@Test(.timeLimit(.minutes(1)))
	func aWatcherThatDoesNotReadIsDisconnectedWithResourceExhausted() async throws {
		let policy = WatchPolicy(queueSize: 4, maxResyncs: 1, resyncWindow: .seconds(60), stallTimeout: .seconds(1))
		try await withNode(policy: policy) { kernel, control in
			do {
				try await control.watch(Nt_WatchRequest()) { response in
					var iterator = response.messages.makeAsyncIterator()
					_ = try await iterator.next()   // the snapshot, then nothing is read for a while
					for number in 0..<2_000 { kernel.inbox.send(errorInput("flood \(number)")) }
					try await Task.sleep(for: .seconds(3))
					while try await iterator.next() != nil {}
					Issue.record("the watcher was not disconnected")
				}
			} catch let error as RPCError {
				#expect(error.code == .resourceExhausted)
			}
		}
	}

	@Test(.timeLimit(.minutes(1)))
	func aServerOnPortZeroSaysWhereItListensAsAClientConnects() async throws {
		let kernel = try Kernel(config: KernelConfig(traderId: "TESTER-001"), clock: LiveClock())
		let server = NodeServer(control: NodeControl(kernel: kernel), listen: try NodeAddress.parse("127.0.0.1:0"))
		let serving = Task { try await server.run() }
		let bound = try await server.boundAddress()
		guard case .tcp(let host, let port) = bound else { Issue.record("not TCP: \(bound)"); return }
		#expect(host == "127.0.0.1" && port > 0)
		#expect(try NodeAddress.parse(bound.description) == bound)
		let summary = try await NodeClient(address: bound).summary()
		#expect(summary.hasPrefix("node created"))
		server.shutdown()
		serving.cancel()
	}
}
