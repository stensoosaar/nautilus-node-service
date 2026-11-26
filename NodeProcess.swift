//
//  NodeProcess.swift
//
//  A node that runs as a process of its own: `nt start` spawns `nt serve` detached, and `nt status`
//  and `nt stop` find it again. What is kept, per control address, in `~/.nt` (or `$NT_HOME`):
//
//    node-<address>.json   the pid, when it started, where it listens, the arguments it got
//    node-<address>.log    what the node printed (its output of the last start)
//
//  One node per control address: the files are named after the address, so a second node needs
//  another `--listen`. A node started by hand (`nt serve` in a terminal or a container) has no
//  files; the clients then go by the control address alone.
//

import Foundation

/// What `nt start` writes about the node it spawned.
public struct NodeProcessRecord: Codable, Sendable, Equatable {
	public var pid: Int32
	public var started: Date
	/// `NodeAddress.description` of the control service.
	public var address: String
	public var log: String
	/// The arguments of `nt serve` as the node got them.
	public var arguments: [String]

	public init(pid: Int32, started: Date, address: String, log: String, arguments: [String]) {
		self.pid = pid
		self.started = started
		self.address = address
		self.log = log
		self.arguments = arguments
	}
}

/// Where the record and the log of the node at one control address are.
public struct NodeFiles: Sendable, Equatable {
	public let directory: URL
	public let key: String

	/// `home` is `$NT_HOME`, else `~/.nt`.
	public init(address: NodeAddress, home: URL? = nil) {
		self.directory = home ?? Self.defaultHome()
		self.key = Self.key(for: address)
	}

	public var record: URL { directory.appendingPathComponent("node-\(key).json") }
	public var log: URL { directory.appendingPathComponent("node-\(key).log") }

	static func defaultHome() -> URL {
		if let path = ProcessInfo.processInfo.environment["NT_HOME"], !path.isEmpty {
			return URL(fileURLWithPath: path, isDirectory: true)
		}
		return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".nt", isDirectory: true)
	}

	/// The address as a file name: `127.0.0.1:7410` is `127.0.0.1_7410`.
	static func key(for address: NodeAddress) -> String {
		let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ".-"))
		return String(address.description.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" })
	}

	/// The record, nil when there is none or it cannot be read.
	public func read() -> NodeProcessRecord? {
		guard let data = try? Data(contentsOf: record) else { return nil }
		let decoder = JSONDecoder()
		decoder.dateDecodingStrategy = .iso8601
		return try? decoder.decode(NodeProcessRecord.self, from: data)
	}

	public func write(_ value: NodeProcessRecord) throws {
		try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
		let encoder = JSONEncoder()
		encoder.dateEncodingStrategy = .iso8601
		encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
		try encoder.encode(value).write(to: record, options: .atomic)
	}

	public func removeRecord() {
		try? FileManager.default.removeItem(at: record)
	}
}

public enum NodeProcess {

	public struct NotAStartCommand: Error, CustomStringConvertible {
		public var description: String { "the command line does not start with `start`" }
	}

	/// The arguments of the `nt serve` that `nt start` spawns: the same as given, `start` replaced by
	/// `serve`, and `--detached` so the node leaves the terminal's session. `arguments` is the
	/// command line without the executable.
	public static func serveArguments(fromStart arguments: [String]) throws -> [String] {
		guard arguments.first == "start" else { throw NotAStartCommand() }
		return ["serve"] + arguments.dropFirst() + ["--detached"]
	}

	/// Spawns `executable` with its output in `log` (emptied first) and no input. The caller keeps
	/// the `Process`: it is the one to ask whether the child is still running while it starts.
	public static func spawn(executable: URL, arguments: [String], log: URL) throws -> Process {
		try FileManager.default.createDirectory(at: log.deletingLastPathComponent(), withIntermediateDirectories: true)
		FileManager.default.createFile(atPath: log.path, contents: nil)
		let output = try FileHandle(forWritingTo: log)
		defer { try? output.close() }
		let process = Process()
		process.executableURL = executable
		process.arguments = arguments
		process.standardInput = FileHandle.nullDevice
		process.standardOutput = output
		process.standardError = output
		try process.run()
		return process
	}

	/// True while a process with this id exists (this user's, or one we may not signal).
	public static func isAlive(_ pid: Int32) -> Bool {
		guard pid > 0 else { return false }
		return kill(pid, 0) == 0 || errno == EPERM
	}

	/// SIGKILL: for a node that does not answer.
	public static func forceKill(pid: Int32) {
		_ = kill(pid, SIGKILL)
	}

	/// The last `lines` lines of a text file; empty when it is missing.
	public static func tail(of url: URL, lines: Int) -> String {
		guard let text = try? String(contentsOf: url, encoding: .utf8) else { return "" }
		let all = text.split(separator: "\n", omittingEmptySubsequences: false)
		let trimmed = all.last == "" ? all.dropLast() : all[...]
		return trimmed.suffix(lines).joined(separator: "\n")
	}

	/// `45s`, `12m 5s`, `3h 20m`, `2d 4h`.
	public static func duration(seconds: Int) -> String {
		let s = max(0, seconds)
		if s < 60 { return "\(s)s" }
		if s < 3_600 { return "\(s / 60)m \(s % 60)s" }
		if s < 86_400 { return "\(s / 3_600)h \((s % 3_600) / 60)m" }
		return "\(s / 86_400)d \((s % 86_400) / 3_600)h"
	}
}
