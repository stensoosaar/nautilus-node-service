//
//  ProgressTextTests.swift
//
//  The progress line of a backtest and the figures of a live watch, from the engine's equity points: net assets, the change
//  since the first point, CAGR over the day closes, and where the replay is in its period.
//

import Foundation
import NautilusTrader
import Testing
@testable import NodeService

private let day: UInt64 = 86_400_000_000_000
private let hour: UInt64 = 3_600_000_000_000
/// 2026-01-01 00:00 UTC.
private let newYear: UInt64 = 1_767_225_600_000_000_000

private func point(_ equity: Decimal, at ts: UInt64) -> EquityUpdate {
	EquityUpdate(accountId: "XNAS-001", tsEvent: ts, equity: Money(equity, .USD), byCurrency: [Money(equity, .USD)],
				 quality: .fresh)
}

private func progress(_ points: [EquityUpdate]) -> EquityProgress {
	var progress = EquityProgress()
	for p in points { progress.apply(p) }
	return progress
}

@Suite("Progress text")
struct ProgressTextTests {

	@Test("Figures: net assets are the last point's equity, grouped; the change against the first point")
	func figures() {
		let p = progress([point(100_000, at: newYear + hour), point(104_210.4, at: newYear + 2 * hour)])
		#expect(ProgressText.figures(p) == "net 104,210 USD  +4.21 %  CAGR –")
	}

	@Test("CAGR is the library's over the day closes, shown from 30 days of returns, recalculated when a day closes")
	func cagr() {
		// One point an hour into each day, equity up 0.1 % a day, for 40 days.
		var points: [EquityUpdate] = []
		var equity: Decimal = 100_000
		for d in 0..<40 {
			points.append(point(equity, at: newYear + UInt64(d) * day + hour))
			equity *= Decimal(string: "1.001")!
		}
		let early = progress(Array(points.prefix(20)))
		#expect(ProgressText.cagr(early) == "–")                         // 19 days of returns
		let p = progress(points)
		#expect(p.returnsCount >= 30)
		// The value is the library's CAGR over the same day closes, from before the last (still open) day.
		let closes = points.dropLast().map { EquityPoint(ts: $0.tsEvent, equity: NSDecimalNumber(decimal: $0.equity!.amount).doubleValue) }
		let expected = CAGR().calculate(returns: PortfolioAnalyzer.dailyReturns(equity: closes) ?? [])
		#expect(p.cagr == expected)
		#expect(ProgressText.cagr(p) == String(format: "%.2f %%", (expected ?? 0) * 100))
	}

	@Test("A point without an equity in one currency is left out")
	func noEquity() {
		var p = EquityProgress()
		p.apply(EquityUpdate(accountId: "XNAS-001", tsEvent: newYear, equity: nil,
							 byCurrency: [Money(10, .EUR), Money(20, .USD)], quality: .fresh))
		#expect(p.net == nil && p.first == nil)
		#expect(ProgressText.figures(p) == "CAGR –")
	}

	@Test("The backtest line: the data day, a bar over the period, the days left")
	func backtestLine() {
		let p = progress([point(100_000, at: newYear), point(100_000, at: newYear + 25 * day + hour)])
		let line = ProgressText.backtestLine(p, fromNs: newYear, toNs: newYear + 100 * day, width: 20)
		#expect(line == "2026-01-26  ▕█████░░░░░░░░░░░░░░░▏ 75 days left  net 100,000 USD  +0.00 %  CAGR –")
	}

	@Test("At the end of the period the bar is full and nothing is left")
	func end() {
		let p = progress([point(100_000, at: newYear), point(1_234_567, at: newYear + 10 * day)])
		let line = ProgressText.backtestLine(p, fromNs: newYear, toNs: newYear + 10 * day, width: 4)
		#expect(line == "2026-01-11  ▕████▏ 0 days left  net 1,234,567 USD  +1134.57 %  CAGR –")
		#expect(ProgressText.grouped(-1_234) == "-1,234")
		#expect(ProgressText.grouped(999) == "999")
	}
}
