//
//  NodeProcessTests.swift
//
//  The files and the process handling behind `nt start`, `nt stop` and `nt status`. No node is
//  started: the child is a shell that prints a line.
//

import Foundation
import Testing
@testable import NodeService

private func temporaryDirectory() throws -> URL {
	let url = FileManager.default.temporaryDirectory.appendingPathComponent("nt-test-\(UUID().uuidString)", isDirectory: true)
	try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
	return url
}

@Suite("Node process")
struct NodeProcessTests {

	@Test func startBecomesServeAndDetached() throws {
		let arguments = try NodeProcess.serveArguments(fromStart: ["start", "--mode", "paper", "--symbols", "start", "IDEALPRO:EUR/USD"])
		#expect(arguments == ["serve", "--mode", "paper", "--symbols", "start", "IDEALPRO:EUR/USD", "--detached"])
	}

	@Test func onlyAStartCommandIsRewritten() {
		#expect(throws: NodeProcess.NotAStartCommand.self) { try NodeProcess.serveArguments(fromStart: ["serve", "--mode", "paper"]) }
		#expect(throws: NodeProcess.NotAStartCommand.self) { try NodeProcess.serveArguments(fromStart: []) }
	}

	@Test func theFilesAreNamedAfterTheAddress() throws {
		let home = URL(fileURLWithPath: "/tmp/nt-home", isDirectory: true)
		let tcp = NodeFiles(address: .tcp(host: "127.0.0.1", port: 7410), home: home)
		#expect(tcp.record.path == "/tmp/nt-home/node-127.0.0.1_7410.json")
		#expect(tcp.log.path == "/tmp/nt-home/node-127.0.0.1_7410.log")
		let other = NodeFiles(address: .tcp(host: "127.0.0.1", port: 7411), home: home)
		#expect(other.record != tcp.record)
		let socket = NodeFiles(address: .unixSocket(path: "/tmp/nt.sock"), home: home)
		#expect(socket.key == "unix__tmp_nt.sock")
	}

	@Test func aRecordIsWrittenReadAndRemoved() throws {
		let home = try temporaryDirectory()
		defer { try? FileManager.default.removeItem(at: home) }
		let files = NodeFiles(address: .tcp(host: "127.0.0.1", port: 7410), home: home)
		#expect(files.read() == nil)

		let record = NodeProcessRecord(pid: 4242, started: Date(timeIntervalSince1970: 1_700_000_000), address: "127.0.0.1:7410",
									   log: files.log.path, arguments: ["serve", "--mode", "paper", "--detached"])
		try files.write(record)
		#expect(files.read() == record)

		files.removeRecord()
		#expect(files.read() == nil)
	}

	@Test func aBrokenRecordReadsAsNone() throws {
		let home = try temporaryDirectory()
		defer { try? FileManager.default.removeItem(at: home) }
		let files = NodeFiles(address: .tcp(host: "127.0.0.1", port: 7410), home: home)
		try Data("not json".utf8).write(to: files.record)
		#expect(files.read() == nil)
	}

	@Test func aSpawnedChildWritesToTheLogAndEnds() throws {
		let home = try temporaryDirectory()
		defer { try? FileManager.default.removeItem(at: home) }
		let log = home.appendingPathComponent("child.log")
		try Data("an older run\n".utf8).write(to: log)

		let process = try NodeProcess.spawn(executable: URL(fileURLWithPath: "/bin/sh"),
											arguments: ["-c", "echo hello from the node; echo and an error >&2; exit 3"], log: log)
		let pid = process.processIdentifier
		#expect(NodeProcess.isAlive(pid) || !process.isRunning)
		process.waitUntilExit()

		#expect(process.terminationStatus == 3)
		let text = try String(contentsOf: log, encoding: .utf8)
		#expect(text.contains("hello from the node"))
		#expect(text.contains("and an error"))
		#expect(!text.contains("an older run"))                  // the log is the last run's
		#expect(!NodeProcess.isAlive(pid))
	}

	@Test func theOwnProcessIsAliveAndNonsenseIsNot() {
		#expect(NodeProcess.isAlive(ProcessInfo.processInfo.processIdentifier))
		#expect(!NodeProcess.isAlive(0))
		#expect(!NodeProcess.isAlive(-5))
	}

	@Test func theTailIsTheLastLines() throws {
		let home = try temporaryDirectory()
		defer { try? FileManager.default.removeItem(at: home) }
		let log = home.appendingPathComponent("x.log")
		try Data("one\ntwo\nthree\nfour\n".utf8).write(to: log)
		#expect(NodeProcess.tail(of: log, lines: 2) == "three\nfour")
		#expect(NodeProcess.tail(of: log, lines: 10) == "one\ntwo\nthree\nfour")
		#expect(NodeProcess.tail(of: home.appendingPathComponent("missing.log"), lines: 3) == "")
	}

	@Test func durationsReadShort() {
		#expect(NodeProcess.duration(seconds: 45) == "45s")
		#expect(NodeProcess.duration(seconds: 725) == "12m 5s")
		#expect(NodeProcess.duration(seconds: 3 * 3_600 + 20 * 60 + 9) == "3h 20m")
		#expect(NodeProcess.duration(seconds: 2 * 86_400 + 4 * 3_600) == "2d 4h")
		#expect(NodeProcess.duration(seconds: -3) == "0s")
	}
}

@Suite("Node status summary")
struct NodeSummaryTests {

	@Test func theSummaryHasTheHeadAndTheCountsButNoLists() {
		var snapshot = Nt_Snapshot()
		snapshot.nodeState = "running"
		snapshot.tradingState = "active"
		snapshot.sequence = 17
		snapshot.startupFailures = ["no market data"]
		let text = Report.summary(snapshot)
		let lines = text.split(separator: "\n").map(String.init)
		#expect(lines.first?.hasPrefix("node running, trading active, at event #17") == true)
		#expect(lines.contains("  startup failed: no market data"))
		#expect(lines.contains("strategies: none"))
		#expect(lines.last == "positions: 0, open orders: 0")
		#expect(!text.contains("account"))
	}

	@Test func theSnapshotListsTheWatchlistsTheSummaryDoesNot() {
		var snapshot = Nt_Snapshot()
		snapshot.nodeState = "running"
		snapshot.tradingState = "active"
		snapshot.watchlists = [
			Nt_Watchlist.with { $0.strategy = "MB-001"; $0.instruments = ["XNAS:NVDA.USD", "XNYS:GE.USD"] },
			Nt_Watchlist.with { $0.strategy = "S-002" },
		]
		let lines = Report.snapshot(snapshot).split(separator: "\n").map(String.init)
		#expect(lines.contains("watchlist MB-001 (2): XNAS:NVDA.USD XNYS:GE.USD"))
		#expect(lines.contains("watchlist S-002 (0): empty"))
		#expect(!Report.summary(snapshot).contains("watchlist"))
	}

	@Test func theSummaryShowsTheLinesAndWarnsOfTheUnresolvedInstruments() {
		var snapshot = Nt_Snapshot()
		snapshot.nodeState = "running"
		snapshot.tradingState = "active"
		snapshot.lines = [Nt_Lines.with {
			$0.client = "TWS"; $0.capacity = 100; $0.inUse = 100; $0.notSubscribed = ["XNAS:A.USD", "XNAS:B.USD"]
		}]
		snapshot.unresolved = [Nt_Unresolved.with { $0.instrument = "XNYS:BRK.B.USD"; $0.reason = "IB 200 No security definition" }]
		let lines = Report.summary(snapshot).split(separator: "\n").map(String.init)
		#expect(lines.contains("lines TWS: 100 of 100 in use, 2 watched without a line: XNAS:A.USD XNAS:B.USD"), "\(lines)")
		#expect(lines.contains("warning: 1 instrument not resolved, left out:"))
		#expect(lines.contains("  XNYS:BRK.B.USD: IB 200 No security definition"))
	}

	@Test func theSummarySaysWhatTheNodeIsTheSnapshotListsTheUniverse() {
		var snapshot = Nt_Snapshot()
		snapshot.nodeState = "running"
		snapshot.tradingState = "active"
		snapshot.universe = ["XNAS:AAPL.USD", "XNAS:MU.USD"]
		snapshot.info = Nt_Info.with {
			$0.runType = "paper"; $0.strategy = "ema-pivot"; $0.universe = "four"; $0.parameters = ["slow": "26", "fast": "12"]
			$0.startedNs = 1_765_000_000_000_000_000
		}
		let summary = Report.summary(snapshot).split(separator: "\n").map(String.init)
		#expect(summary.contains("ema-pivot, paper, universe four (2 instruments), built 2025-12-06T05:46:40Z"), "\(summary)")
		#expect(!summary.contains { $0.hasPrefix("universe (") })
		let full = Report.snapshot(snapshot).split(separator: "\n").map(String.init)
		#expect(full.contains("parameters: fast=12, slow=26"))
		#expect(full.contains("universe (2): XNAS:AAPL.USD XNAS:MU.USD"))
	}

	@Test func aNodeThatSaysNothingAboutItselfGetsNoLine() {
		var snapshot = Nt_Snapshot()
		snapshot.nodeState = "running"
		snapshot.tradingState = "active"
		#expect(Report.what(snapshot) == nil)
		snapshot.universe = ["XNAS:AAPL.USD"]
		#expect(Report.what(snapshot) == "universe: 1 instrument")
	}

	@Test func aStrategyShowsItsWarmUpStageWhenItHasOne() {
		var snapshot = Nt_Snapshot()
		snapshot.nodeState = "running"
		snapshot.tradingState = "active"
		snapshot.strategies = [
			Nt_Strategy.with { $0.id = "MB-001"; $0.state = "running"; $0.stage = "collecting prices" },
			Nt_Strategy.with { $0.id = "S-002"; $0.state = "running" },
		]
		let lines = Report.summary(snapshot).split(separator: "\n").map(String.init)
		#expect(lines.contains("strategies: MB-001 running (collecting prices), S-002 running"), "\(lines)")
	}
}
