//
//  ProgressTextTests.swift
//
//  The progress line of a backtest and the figures of a live watch: net assets, change, CAGR from the engine's
//  performance snapshot, and where the replay is in its period.
//

import Foundation
import NautilusTrader
import Testing
@testable import NodeService

private let day: UInt64 = 86_400_000_000_000
/// 2026-01-01 00:00 UTC.
private let newYear: UInt64 = 1_767_225_600_000_000_000

private func snapshot(at ts: UInt64, balance: Decimal, unrealized: Decimal, percent: Double?, returnsDays: Int,
					  cagr: Double?) -> PerformanceSnapshot {
	PerformanceSnapshot(accountId: "XNAS-001", tsEvent: ts, currency: .USD, startingBalance: Money(100_000, .USD),
						balance: Money(balance, .USD), unrealizedPnl: Money(unrealized, .USD), realizedPnl: nil,
						totalPnl: nil, totalPnlPercent: percent, tradeCount: 3, returnsSource: .equityCurve,
						returnsCount: returnsDays, quality: .fresh,
						statistics: cagr.map { ["CAGR (252 days)": $0, "Win Rate": 0.5] } ?? ["Win Rate": 0.5])
}

@Suite("Progress text")
struct ProgressTextTests {

	@Test("Figures: net assets are balance plus unrealized, grouped; the change and CAGR as percentages")
	func figures() {
		let s = snapshot(at: newYear, balance: 101_000, unrealized: 3_210.4, percent: 4.2, returnsDays: 60, cagr: 0.189)
		#expect(ProgressText.figures(s) == "net 104,210 USD  +4.20 %  CAGR 18.90 %")
	}

	@Test("CAGR is a dash before 30 days of returns, and when the statistic is missing")
	func earlyCagr() {
		#expect(ProgressText.figures(snapshot(at: newYear, balance: 99_500, unrealized: 0, percent: -0.5, returnsDays: 12,
											  cagr: -0.3)) == "net 99,500 USD  -0.50 %  CAGR –")
		#expect(ProgressText.figures(snapshot(at: newYear, balance: 99_500, unrealized: 0, percent: nil, returnsDays: 90,
											  cagr: nil)) == "net 99,500 USD  CAGR –")
	}

	@Test("The backtest line: the data day, a bar over the period, the days left")
	func backtestLine() {
		let s = snapshot(at: newYear + 25 * day + 3_600_000_000_000, balance: 100_000, unrealized: 0, percent: 0,
						 returnsDays: 25, cagr: nil)
		let line = ProgressText.backtestLine(s, fromNs: newYear, toNs: newYear + 100 * day, width: 20)
		#expect(line == "2026-01-26  ▕█████░░░░░░░░░░░░░░░▏ 75 days left  net 100,000 USD  +0.00 %  CAGR –")
	}

	@Test("At the end of the period the bar is full and nothing is left")
	func end() {
		let s = snapshot(at: newYear + 10 * day, balance: 1_234_567, unrealized: 0, percent: 1_134.567, returnsDays: 10, cagr: nil)
		let line = ProgressText.backtestLine(s, fromNs: newYear, toNs: newYear + 10 * day, width: 4)
		#expect(line == "2026-01-11  ▕████▏ 0 days left  net 1,234,567 USD  +1134.57 %  CAGR –")
		#expect(ProgressText.grouped(-1_234) == "-1,234")
		#expect(ProgressText.grouped(999) == "999")
	}
}
