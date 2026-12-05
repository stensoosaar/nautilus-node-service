//
//  ReportText.swift
//
//  `nt report` as text: the library's `PerformanceReport` laid out for a terminal. Statistics by upstream's names, the
//  worst drawdowns, yearly returns, a monthly grid (year x month, compounded, UTC), and trades by instrument. Pure
//  formatting: every number comes from the report.
//

import Foundation
import NautilusTrader

public enum ReportText {

	/// The statistics shown first, in this order (upstream's names); the rest follow by name.
	static let headline = ["Total PnL", "CAGR (252 days)", "Sharpe Ratio (252 days)", "Sortino Ratio (252 days)",
						   "Calmar Ratio (252 days)", "Max Drawdown", "Returns Volatility (252 days)", "Win Rate",
						   "Profit Factor", "Expectancy"]

	public static func render(header: [String], report: PerformanceReport) -> String {
		var lines = header
		lines.append("")
		lines.append(contentsOf: statistics(report.statistics))
		if !report.drawdowns.isEmpty {
			lines.append("")
			lines.append("worst drawdowns")
			for d in report.drawdowns {
				let recovery = d.recoveryTs.map { "recovered \(day($0))" } ?? "not recovered"
				lines.append("  \(percent(d.depth))  peak \(day(d.peakTs))  valley \(day(d.valleyTs))  \(recovery)  \(days(d.durationNs)) days")
			}
		}
		if let years = report.periodReturns[.year], !years.isEmpty {
			lines.append("")
			lines.append("yearly returns")
			for y in years { lines.append("  \(year(y.start))  \(percent(y.value))") }
		}
		if let months = report.periodReturns[.month], !months.isEmpty {
			lines.append("")
			lines.append(contentsOf: monthlyGrid(months))
		}
		if !report.byInstrument.isEmpty {
			lines.append("")
			lines.append("trades by instrument (closed)")
			for a in report.byInstrument {
				lines.append("  \(a.key)  \(a.trades) trades, \(a.winners) won, \(a.losers) lost, pnl \(number(a.realizedPnl)) \(a.currency)")
			}
		}
		let open = report.trades.filter(\.isOpen).count
		lines.append("")
		lines.append("\(report.trades.count) trades (\(open) open), \(report.equity.count) equity points, \(report.returns.count) days of returns")
		return lines.joined(separator: "\n")
	}

	static func statistics(_ values: [String: Double]) -> [String] {
		guard !values.isEmpty else { return ["no statistics yet"] }
		let first = headline.filter { values[$0] != nil }
		let rest = values.keys.filter { !headline.contains($0) }.sorted()
		let width = (first + rest).map(\.count).max() ?? 0
		return (first + rest).map { name in
			"  " + name.padding(toLength: width, withPad: " ", startingAt: 0) + "  " + number(values[name] ?? .nan)
		}
	}

	/// Months as rows of years, one column per month, then the year's compounded total.
	static func monthlyGrid(_ months: [PerformanceReport.PeriodReturn]) -> [String] {
		var calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = TimeZone(identifier: "UTC")!
		var byYear: [Int: [Int: Double]] = [:]
		for m in months {
			let parts = calendar.dateComponents([.year, .month], from: date(m.start))
			guard let y = parts.year, let mo = parts.month else { continue }
			byYear[y, default: [:]][mo] = m.value
		}
		let names = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
		var lines = ["monthly returns (%)", "  year " + names.map { $0.leftPadded(7) }.joined() + "   year".leftPadded(9)]
		for y in byYear.keys.sorted() {
			let row = byYear[y] ?? [:]
			let cells = (1...12).map { m in row[m].map { String(format: "%.2f", $0 * 100).leftPadded(7) } ?? "".leftPadded(7) }
			let total = row.values.reduce(1.0) { $0 * (1 + $1) } - 1
			lines.append("  \(y) " + cells.joined() + String(format: "%.2f", total * 100).leftPadded(9))
		}
		return lines
	}

	// MARK: Formats

	static func number(_ value: Double) -> String {
		guard value.isFinite else { return "n/a" }
		return abs(value) >= 1_000 ? String(format: "%.2f", value) : String(format: "%.4f", value)
	}

	static func percent(_ value: Double) -> String { String(format: "%.2f%%", value * 100) }

	static func date(_ ns: UInt64) -> Date { Date(timeIntervalSince1970: Double(ns / 1_000_000_000)) }

	static func formatted(_ ns: UInt64, _ format: String) -> String {
		let formatter = DateFormatter()
		formatter.locale = Locale(identifier: "en_US_POSIX")
		formatter.timeZone = TimeZone(identifier: "UTC")
		formatter.dateFormat = format
		return formatter.string(from: date(ns))
	}

	public static func day(_ ns: UInt64) -> String { formatted(ns, "yyyy-MM-dd") }
	public static func minute(_ ns: UInt64) -> String { formatted(ns, "yyyy-MM-dd HH:mm") + " UTC" }
	static func year(_ ns: UInt64) -> String { formatted(ns, "yyyy") }
	static func days(_ ns: UInt64) -> String { String(format: "%.1f", Double(ns) / 86_400_000_000_000) }
}

private extension String {
	func leftPadded(_ width: Int) -> String {
		count >= width ? self : String(repeating: " ", count: width - count) + self
	}
}
