//
//  NodeServer.swift
//
//  The control service on a TCP port or a Unix socket, plain text. `run()` serves until
//  `shutdown()`; the node's stop ends every watch by itself (the stream ends after the node's
//  `stopped` event), so a graceful shutdown after `Kernel.run()` returns does not wait long.
//
//  No authentication: see `NodeAddress.isLoopback` and the decision in the design note.
//

import Foundation
import GRPCCore
import GRPCNIOTransportHTTP2
import NautilusTraderControl

public final class NodeServer: Sendable {
	private let server: GRPCServer<HTTP2ServerTransport.Posix>
	public let address: NodeAddress

	public init(control: NodeControl, listen address: NodeAddress, policy: WatchPolicy = WatchPolicy()) {
		self.address = address
		let transport: HTTP2ServerTransport.Posix
		switch address {
		case .tcp(let host, let port):
			if host.contains(":") {
				transport = .http2NIOPosix(address: .ipv6(host: host, port: port), transportSecurity: .plaintext)
			} else {
				transport = .http2NIOPosix(address: .ipv4(host: host, port: port), transportSecurity: .plaintext)
			}
		case .unixSocket(let path):
			Self.removeStaleSocket(at: path)
			transport = .http2NIOPosix(address: .unixDomainSocket(path: path), transportSecurity: .plaintext)
		}
		self.server = GRPCServer(transport: transport, services: [ControlService(control: control, policy: policy)])
	}

	/// Serves until `shutdown()` or until the task is cancelled. Throws if it cannot listen.
	public func run() async throws {
		try await server.serve()
	}

	/// Returns the address once the server is listening; throws if it could not (the port is taken, say).
	/// Call it after `run()` was started in a task.
	public func waitUntilListening() async throws -> String {
		guard let bound = try await server.listeningAddress else { return "\(address)" }
		return "\(bound)"
	}

	/// The address the server listens on, as a client connects to it: the port it was given, or the one the system chose
	/// for port 0. Call it after `run()` was started in a task. (`waitUntilListening()` returns gRPC's own text for it,
	/// `[ipv4]127.0.0.1:7410`, which `NodeAddress.parse` does not read.)
	public func boundAddress() async throws -> NodeAddress {
		guard let bound = try await server.listeningAddress else { return address }
		if let v4 = bound.ipv4 { return .tcp(host: v4.host, port: v4.port) }
		if let v6 = bound.ipv6 { return .tcp(host: v6.host, port: v6.port) }
		if let socket = bound.unixDomainSocket { return .unixSocket(path: socket.path) }
		return address
	}

	/// Stops listening and lets what is in progress finish.
	public func shutdown() {
		server.beginGracefulShutdown()
	}

	/// A socket file left by a run that did not clean up would make the bind fail. Only a socket is removed.
	private static func removeStaleSocket(at path: String) {
		guard let attributes = try? FileManager.default.attributesOfItem(atPath: path),
			  attributes[.type] as? FileAttributeType == .typeSocket else { return }
		try? FileManager.default.removeItem(atPath: path)
	}
}
