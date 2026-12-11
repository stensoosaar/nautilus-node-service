//
//  ReportTests.swift
//
//  How `nt status` and `nt watch` print what the service sends (`Report`).
//

import Foundation
import Testing
@testable import NodeService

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
