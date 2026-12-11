//
//  Report.swift
//
//  How `nt status` and `nt watch` print what the service sends.
//

import Foundation

enum Report {

	static func time(_ ns: UInt64) -> String {
		ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: Double(ns) / 1_000_000_000))
	}

	/// One line per event: `#sequence time kind subject: text`.
	static func line(_ event: Nt_Event) -> String {
		let subject = event.subject.isEmpty ? "" : " \(event.subject)"
		return "#\(event.sequence) \(time(event.tsEvent)) \(event.kind)\(subject): \(event.text)"
	}

	/// What a watch item prints: an event as one line, a snapshot as the whole report.
	static func item(_ item: Nt_WatchItem) -> String {
		switch item.item {
		case .snapshot(let snapshot)?:
			return (item.resync ? "resync: events were lost, state again\n" : "") + self.snapshot(snapshot)
		case .event(let event)?:
			return line(event)
		case nil:
			return ""
		}
	}

	/// `MB-001 running (collecting prices)`: the state, and the stage when the strategy says one.
	static func strategy(_ s: Nt_Strategy) -> String {
		"\(s.id) \(s.state)" + (s.stage.isEmpty ? "" : " (\(s.stage))")
	}

	/// `lines TWS: 47 of 100 in use, 2 watched without a line: XNAS:A.USD XNAS:B.USD`.
	static func lines(_ l: Nt_Lines) -> String {
		"lines \(l.client): \(l.inUse) of \(l.capacity) in use"
			+ (l.notSubscribed.isEmpty ? "" : ", \(l.notSubscribed.count) watched without a line: "
				+ l.notSubscribed.joined(separator: " "))
	}

	/// The first lines of a snapshot: the node's and trading state, startup failures, strategies, data lines and
	/// the instruments the adapter could not identify.
	private static func head(_ s: Nt_Snapshot) -> [String] {
		var lines: [String] = []
		lines.append("node \(s.nodeState), trading \(s.tradingState), at event #\(s.sequence) \(time(s.tsEvent))")
		if let what = what(s) { lines.append(what) }
		for failure in s.startupFailures { lines.append("  startup failed: \(failure)") }
		lines.append("strategies: \(s.strategies.isEmpty ? "none" : s.strategies.map(strategy).joined(separator: ", "))")
		lines += s.lines.map(self.lines)
		if !s.unresolved.isEmpty {
			lines.append("warning: \(s.unresolved.count) instrument\(s.unresolved.count == 1 ? "" : "s") not resolved, left out:")
			lines += s.unresolved.map { "  \($0.instrument): \($0.reason)" }
		}
		return lines
	}

	/// `ema-pivot, paper, universe ema-pivot (4 instruments), built 2026-12-11T07:45:42Z`: what the host said the node is,
	/// and the size of its universe. Nil from a node that reports neither (built before they were reported).
	static func what(_ s: Nt_Snapshot) -> String? {
		let count = "\(s.universe.count) instrument\(s.universe.count == 1 ? "" : "s")"
		guard s.hasInfo else { return s.universe.isEmpty ? nil : "universe: \(count)" }
		let info = s.info
		return "\(info.strategy), \(info.runType), universe \(info.universe) (\(count)), built \(time(info.startedNs))"
	}

	/// What `nt status` adds to the process line: the head and the counts, no accounts or lists.
	static func summary(_ s: Nt_Snapshot) -> String {
		(head(s) + ["positions: \(s.positions.count), open orders: \(s.orders.count)"]).joined(separator: "\n")
	}

	static func snapshot(_ s: Nt_Snapshot) -> String {
		var lines = head(s)
		if s.hasInfo, !s.info.parameters.isEmpty {
			lines.append("parameters: " + s.info.parameters.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }
				.joined(separator: ", "))
		}
		if !s.universe.isEmpty {
			lines.append("universe (\(s.universe.count)): " + s.universe.joined(separator: " "))
		}
		for watchlist in s.watchlists {
			lines.append("watchlist \(watchlist.strategy) (\(watchlist.instruments.count)): "
				+ (watchlist.instruments.isEmpty ? "empty" : watchlist.instruments.joined(separator: " ")))
		}

		for account in s.accounts {
			let base = account.baseCurrency.isEmpty ? "no base currency" : "base \(account.baseCurrency)"
			lines.append("account \(account.id) (\(account.type), \(base))")
			for balance in account.balances {
				lines.append("  \(balance.currency): total \(balance.total), locked \(balance.locked), free \(balance.free)")
			}
			for totals in account.byCurrency {
				lines.append("  \(totals.currency) valued: equity \(totals.equity), unrealized pnl \(totals.unrealizedPnl), "
					+ "market value \(totals.marketValue), net exposure \(totals.netExposure)")
			}
			if account.hasInBase {
				let totals = account.inBase
				lines.append("  in \(totals.currency): equity \(totals.equity), unrealized pnl \(totals.unrealizedPnl)"
					+ (account.usesStaleRate ? " (a rate is not current)" : ""))
			}
			if !account.staleInstruments.isEmpty { lines.append("  stale prices: \(account.staleInstruments.joined(separator: ", "))") }
			if !account.unpricedInstruments.isEmpty { lines.append("  no price yet: \(account.unpricedInstruments.joined(separator: ", "))") }
		}

		lines.append("positions: \(s.positions.count)")
		for p in s.positions {
			lines.append("  \(p.strategy) \(p.instrument): \(p.side) \(p.quantity) at \(p.avgPxOpen) (\(p.account))")
		}
		lines.append("open orders: \(s.orders.count)")
		for o in s.orders {
			let avg = o.avgPx.isEmpty ? "" : " avg \(o.avgPx)"
			lines.append("  \(o.clientOrderID) \(o.strategy) \(o.instrument): \(o.side) \(o.quantity), \(o.status), filled \(o.filled)\(avg)")
		}
		return lines.joined(separator: "\n")
	}
}
