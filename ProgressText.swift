//
//  ProgressText.swift
//
//  One line of feedback from a running node, built from the `PerformanceSnapshot` the engine publishes at every
//  equity-curve point (library `docs/backtest-design.md` section 8): net assets, the change since the start, CAGR.
//  A backtest adds where it is in its period, which the CLI knows (`--from`, `--to`):
//
//      2026-03-14  ▕████████░░░░░░░░░░░░▏ 112 days left  net 104,210 USD  +4.20 %  CAGR 18.90 %
//
//  The numbers are the library's (net assets = balance + unrealized PnL, `totalPnlPercent`, the `CAGR (252 days)`
//  statistic); nothing is computed here but the layout. CAGR is shown as "–" before 30 days of returns.
//

import Foundation
import NautilusTrader

public enum ProgressText {

	/// Days of returns before CAGR is shown.
	public static let cagrMinimumDays = 30

	/// `net 104,210 USD  +4.20 %  CAGR 18.90 %`; parts the snapshot lacks are left out.
	public static func figures(_ snapshot: PerformanceSnapshot) -> String {
		var parts: [String] = []
		if let balance = snapshot.balance {
			let net = balance.amount + (snapshot.unrealizedPnl?.amount ?? 0)
			parts.append("net \(grouped(net)) \(balance.currency.code)")
		}
		if let change = snapshot.totalPnlPercent {
			parts.append(String(format: "%+.2f %%", change))
		}
		parts.append("CAGR " + cagr(snapshot))
		return parts.joined(separator: "  ")
	}

	/// The backtest line: the data day, a bar over [fromNs, toNs), the days left, then `figures`.
	public static func backtestLine(_ snapshot: PerformanceSnapshot, fromNs: UInt64, toNs: UInt64, width: Int = 20) -> String {
		let now = min(max(snapshot.tsEvent, fromNs), toNs)
		let fraction = toNs > fromNs ? Double(now - fromNs) / Double(toNs - fromNs) : 1
		let filled = min(width, Int(fraction * Double(width)))
		let bar = "▕" + String(repeating: "█", count: filled) + String(repeating: "░", count: width - filled) + "▏"
		let left = Int(((toNs - now) + day - 1) / day)
		return "\(ReportText.day(now))  \(bar) \(left) day\(left == 1 ? "" : "s") left  \(figures(snapshot))"
	}

	/// The library's CAGR statistic as a percentage, or "–" before `cagrMinimumDays` days of returns.
	static func cagr(_ snapshot: PerformanceSnapshot) -> String {
		guard snapshot.returnsCount >= cagrMinimumDays,
			  let value = snapshot.statistics.first(where: { $0.key.hasPrefix("CAGR") })?.value, value.isFinite else { return "–" }
		return String(format: "%.2f %%", value * 100)
	}

	/// A whole number with thousands separated by commas: `104,210`.
	static func grouped(_ value: Decimal) -> String {
		let whole = NSDecimalNumber(decimal: value).rounding(accordingToBehavior: nil).int64Value
		let digits = String(whole.magnitude)
		var out = ""
		for (index, digit) in digits.enumerated() {
			if index > 0, (digits.count - index) % 3 == 0 { out.append(",") }
			out.append(digit)
		}
		return (whole < 0 ? "-" : "") + out
	}

	private static let day: UInt64 = 86_400_000_000_000
}
