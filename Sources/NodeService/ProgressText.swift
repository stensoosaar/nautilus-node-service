//
//  ProgressText.swift
//
//  One line of feedback from a running node, built from the `EquityUpdate`s the engine pushes at every equity-curve point
//  (library `docs/tearsheet-design.md`, P4: the engine computes no statistics, the client does): net assets, the change
//  since the first point, CAGR. A backtest adds where it is in its period, which the CLI knows (`--from`, `--to`):
//
//      2026-03-14  ▕████████░░░░░░░░░░░░▏ 112 days left  net 104,210 USD  +4.20 %  CAGR 18.90 %
//
//  Net assets are the point's equity (in the account's reporting currency); the change is against the first point;
//  CAGR is the library's statistic (`CAGR`) over the daily returns of the day closes (`PortfolioAnalyzer.dailyReturns`),
//  recalculated when a day closes, not per point. CAGR is shown as "–" before 30 days of returns.
//

import Foundation
import NautilusTrader

/// An account's progress as its equity updates arrive: the first and the last point, the close of each UTC day, and CAGR
/// over those days.
public struct EquityProgress: Sendable {
	/// The first point with an equity: what the change is measured against.
	public private(set) var first: EquityUpdate?
	public private(set) var last: EquityUpdate?
	/// The last point of each UTC day, by day.
	private var closes: [UInt64: EquityPoint] = [:]
	/// Daily returns behind `cagr`.
	public private(set) var returnsCount = 0
	/// The library's CAGR over the days closed so far; nil before there is one.
	public private(set) var cagr: Double?

	public init() {}

	public mutating func apply(_ update: EquityUpdate) {
		guard let equity = update.equity else { return }
		if first == nil { first = update }
		let day = update.tsEvent / Self.day
		let closedADay = (last?.tsEvent).map { $0 / Self.day < day } ?? false
		last = update
		// Over the days closed so far: the new day's first point is not a close yet.
		if closedADay { recalculate() }
		closes[day] = EquityPoint(ts: update.tsEvent, equity: NSDecimalNumber(decimal: equity.amount).doubleValue)
	}

	/// Net assets now.
	public var net: Money? { last?.equity }

	/// The change since the first point, in percent.
	public var changePercent: Double? {
		guard let start = first?.equity?.amount, start != 0, let now = last?.equity?.amount else { return nil }
		return NSDecimalNumber(decimal: (now - start) / start * 100).doubleValue
	}

	private mutating func recalculate() {
		let points = closes.values.sorted { $0.ts < $1.ts }
		guard let returns = PortfolioAnalyzer.dailyReturns(equity: points) else {
			returnsCount = 0
			cagr = nil
			return
		}
		returnsCount = returns.count
		cagr = CAGR().calculate(returns: returns)
	}

	private static let day: UInt64 = 86_400_000_000_000
}

public enum ProgressText {

	/// Days of returns before CAGR is shown.
	public static let cagrMinimumDays = 30

	/// `net 104,210 USD  +4.20 %  CAGR 18.90 %`; parts not known yet are left out.
	public static func figures(_ progress: EquityProgress) -> String {
		var parts: [String] = []
		if let net = progress.net {
			parts.append("net \(grouped(net.amount)) \(net.currency.code)")
		}
		if let change = progress.changePercent {
			parts.append(String(format: "%+.2f %%", change))
		}
		parts.append("CAGR " + cagr(progress))
		return parts.joined(separator: "  ")
	}

	/// The backtest line: the data day, a bar over [fromNs, toNs), the days left, then `figures`.
	public static func backtestLine(_ progress: EquityProgress, fromNs: UInt64, toNs: UInt64, width: Int = 20) -> String {
		let now = min(max(progress.last?.tsEvent ?? fromNs, fromNs), toNs)
		let fraction = toNs > fromNs ? Double(now - fromNs) / Double(toNs - fromNs) : 1
		let filled = min(width, Int(fraction * Double(width)))
		let bar = "▕" + String(repeating: "█", count: filled) + String(repeating: "░", count: width - filled) + "▏"
		let left = Int(((toNs - now) + day - 1) / day)
		return "\(ReportText.day(now))  \(bar) \(left) day\(left == 1 ? "" : "s") left  \(figures(progress))"
	}

	/// CAGR as a percentage, or "–" before `cagrMinimumDays` days of returns.
	static func cagr(_ progress: EquityProgress) -> String {
		guard progress.returnsCount >= cagrMinimumDays, let value = progress.cagr, value.isFinite else { return "–" }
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
