//
//  ReportTextTests.swift
//
//  `nt report` as text: headline statistics first, drawdowns, yearly returns, the monthly grid, attribution.
//

import Foundation
import Testing
import NautilusTrader
@testable import NodeService

private func utc(_ year: Int, _ month: Int, _ day: Int) -> UInt64 {
	var calendar = Calendar(identifier: .gregorian)
	calendar.timeZone = TimeZone(identifier: "UTC")!
	return UInt64(calendar.date(from: DateComponents(year: year, month: month, day: day))!.timeIntervalSince1970) * 1_000_000_000
}

@Suite("ReportText")
struct ReportTextTests {

	/// Jan 30 .. Feb 2 2026, one point a day at 16:00 UTC: +10 %, -10 %, +20 %.
	private var report: PerformanceReport {
		let start = utc(2026, 1, 30) + 16 * 3_600 * 1_000_000_000
		let values = [100.0, 110, 99, 118.8]
		let equity = values.enumerated().map { EquityPoint(ts: start + UInt64($0.offset) * 86_400_000_000_000, equity: $0.element) }
		return PerformanceReport(equity: equity, positions: [])
	}

	@Test func layout() {
		let text = ReportText.render(header: ["run-1  backtest  momentum", "account XNAS-001"], report: report)
		let lines = text.components(separatedBy: "\n")
		#expect(lines[0] == "run-1  backtest  momentum")
		#expect(text.contains("worst drawdowns"))
		#expect(text.contains("  -10.00%  peak 2026-01-31  valley 2026-02-01  recovered 2026-02-02  2.0 days"))
		#expect(text.contains("yearly returns\n  2026  18.80%"))
		#expect(text.contains("monthly returns (%)"))
		// The grid's row (the yearly line starts with the year too): Jan +10 %, Feb (0.9 x 1.2) +8 %, the year +18.8 %.
		let row = lines.last { $0.hasPrefix("  2026 ") }
		#expect(row?.contains("  10.00   8.00") == true)
		#expect(row?.hasSuffix("18.80") == true)
		#expect(text.hasSuffix("0 trades (0 open), 4 equity points, 3 days of returns"))
	}

	@Test("Headline statistics come first, the rest by name")
	func statisticsOrder() {
		let lines = ReportText.statistics(["Win Rate": 0.5, "Alpha (252 days)": 0.1, "Sharpe Ratio (252 days)": 1.25])
		#expect(lines.map { $0.trimmingCharacters(in: .whitespaces).components(separatedBy: "  ").first } ==
				["Sharpe Ratio (252 days)", "Win Rate", "Alpha (252 days)"])
		#expect(ReportText.statistics([:]) == ["no statistics yet"])
	}
}
