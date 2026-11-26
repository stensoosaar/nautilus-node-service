//
//  NodeClient.swift
//
//  The client behind `nt status`, `nt watch`, `nt start` and `nt stop`: one connection per call, plain text.
//  What comes back is text for a terminal; the generated message types stay inside this target.
//

import Foundation
import GRPCCore
import GRPCNIOTransportHTTP2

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
