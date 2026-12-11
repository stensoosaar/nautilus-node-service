//
//  NodeAddress.swift
//
//  Where the control service listens and where its clients connect: a TCP address or a Unix
//  socket. Plain text, no TLS and no authentication yet, so the server only accepts loopback
//  addresses unless asked otherwise (see `isLoopback`).
//

import Foundation

public enum NodeAddress: Sendable, Equatable, CustomStringConvertible {
	case tcp(host: String, port: Int)
	case unixSocket(path: String)

	public enum ParseError: Error, Equatable, CustomStringConvertible {
		case invalid(String)
		public var description: String {
			switch self {
			case .invalid(let text): return "'\(text)' is not host:port"
			}
		}
	}

	/// `host:port` (`127.0.0.1:7410`, `localhost:7410`, `[::1]:7410`). `localhost` means 127.0.0.1.
	public static func parse(_ text: String) throws -> NodeAddress {
		guard let colon = text.lastIndex(of: ":"), let port = Int(text[text.index(after: colon)...]),
			  (0...65_535).contains(port) else { throw ParseError.invalid(text) }
		var host = String(text[..<colon])
		if host.hasPrefix("["), host.hasSuffix("]") { host = String(host.dropFirst().dropLast()) }
		if host == "localhost" { host = "127.0.0.1" }
		guard !host.isEmpty else { throw ParseError.invalid(text) }
		return .tcp(host: host, port: port)
	}

	/// True for a Unix socket and for a loopback TCP address.
	public var isLoopback: Bool {
		switch self {
		case .unixSocket: return true
		case .tcp(let host, _): return host == "127.0.0.1" || host == "::1"
		}
	}

	public var description: String {
		switch self {
		case .tcp(let host, let port): return host.contains(":") ? "[\(host)]:\(port)" : "\(host):\(port)"
		case .unixSocket(let path): return "unix:\(path)"
		}
	}
}
