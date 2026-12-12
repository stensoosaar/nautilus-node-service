//
//  Mapping.swift
//
//  The node's own types (`NodeSnapshot`, `NodeEvent`) onto the messages of nt.proto. Numbers go as
//  text. Each event also gets a one-line `text`, and the engine's own event as JSON where it has
//  a JSON form.
//

import Foundation
import NautilusTrader
import NautilusTraderControl

enum Mapping {

	// MARK: Watch items

	static func makeItem(_ item: WatchItem, info: NodeInfo? = nil) -> Nt_WatchItem {
		switch item {
		case .snapshot(let snapshot, let resync):
			return Nt_WatchItem.with {
				$0.item = .snapshot(makeSnapshot(snapshot, info: info))
				$0.resync = resync
			}
		case .event(let event):
			return Nt_WatchItem.with { $0.item = .event(makeEvent(event)) }
		}
	}

	// MARK: Snapshot

	/// `info`: what the host said the node is (`NodeControl.info`); it travels with every snapshot, which a watch sends
	/// once (and on a resync), not with the events.
	static func makeSnapshot(_ snapshot: NodeSnapshot, info: NodeInfo? = nil) -> Nt_Snapshot {
		Nt_Snapshot.with {
			$0.sequence = snapshot.sequence
			$0.tsEvent = snapshot.tsEvent
			$0.nodeState = snapshot.nodeState.rawValue
			$0.tradingState = snapshot.tradingState.rawValue
			$0.startupFailures = snapshot.startupFailures
			$0.accounts = snapshot.accounts.map(makeAccount)
			$0.positions = snapshot.positions.map(makePosition)
			$0.orders = snapshot.orders.map(makeOrder)
			$0.strategies = snapshot.strategies.map(makeStrategy)
			$0.watchlists = snapshot.watchlists.sorted { $0.key.rawValue < $1.key.rawValue }.map { strategy, instruments in
				Nt_Watchlist.with {
					$0.strategy = strategy.rawValue
					$0.instruments = instruments.map(\.description)
				}
			}
			$0.lines = snapshot.lines.map { line in
				Nt_Lines.with {
					$0.client = "\(line.client)"
					$0.capacity = Int64(line.capacity)
					$0.inUse = Int64(line.inUse)
					$0.notSubscribed = line.notSubscribed.map(\.description)
				}
			}
			$0.unresolved = snapshot.unresolved.sorted { "\($0.key)" < "\($1.key)" }.map { instrument, reason in
				Nt_Unresolved.with {
					$0.instrument = instrument.description
					$0.reason = reason
				}
			}
			$0.universe = snapshot.universe.map(\.description)
			if let info { $0.info = makeInfo(info) }
		}
	}

	static func makeInfo(_ info: NodeInfo) -> Nt_Info {
		Nt_Info.with {
			$0.runType = info.runType
			$0.strategy = info.strategy
			$0.parameters = info.parameters
			$0.universe = info.universe
			$0.startedNs = info.startedNs
		}
	}

	static func makeAccount(_ account: NodeAccount) -> Nt_Account {
		Nt_Account.with {
			$0.id = account.accountId.rawValue
			$0.type = account.type.rawValue
			if let base = account.baseCurrency { $0.baseCurrency = base.code }
			$0.balances = account.balances.map(makeBalance)
			if let valuation = account.valuation {
				$0.byCurrency = valuation.byCurrency.values
					.sorted { $0.currency.code < $1.currency.code }
					.map(makeTotals)
				if let inBase = valuation.inBase { $0.inBase = makeTotals(inBase) }
				$0.usesStaleRate = valuation.usesStaleRate
				$0.staleInstruments = valuation.staleInstruments.map { "\($0)" }.sorted()
				$0.unpricedInstruments = valuation.unpricedInstruments.map { "\($0)" }.sorted()
			}
		}
	}

	static func makeBalance(_ balance: AccountBalance) -> Nt_Balance {
		Nt_Balance.with {
			$0.currency = balance.currency.code
			$0.total = "\(balance.total.amount)"
			$0.locked = "\(balance.locked.amount)"
			$0.free = "\(balance.free.amount)"
		}
	}

	static func makeTotals(_ totals: ValuationTotals) -> Nt_Totals {
		Nt_Totals.with {
			$0.currency = totals.currency.code
			$0.balance = "\(totals.balance.amount)"
			$0.unrealizedPnl = "\(totals.unrealizedPnl.amount)"
			$0.marketValue = "\(totals.marketValue.amount)"
			$0.equity = "\(totals.equity.amount)"
			$0.marginInit = "\(totals.marginInit.amount)"
			$0.marginMaint = "\(totals.marginMaint.amount)"
			$0.netExposure = "\(totals.netExposure.amount)"
		}
	}

	static func makePosition(_ position: Position) -> Nt_Position {
		Nt_Position.with {
			$0.id = position.id.rawValue
			$0.strategy = position.strategyId.rawValue
			$0.instrument = "\(position.instrumentId)"
			$0.account = position.accountId.rawValue
			$0.side = position.side.rawValue
			$0.quantity = "\(abs(position.signedQty))"
			$0.avgPxOpen = "\(position.avgPxOpen)"
			$0.tsOpened = position.tsOpened
		}
	}

	static func makeOrder(_ order: Order) -> Nt_Order {
		Nt_Order.with {
			$0.clientOrderID = order.clientOrderId.rawValue
			$0.strategy = order.strategyId.rawValue
			$0.instrument = "\(order.instrumentId)"
			$0.side = order.side.rawValue
			$0.status = order.status.rawValue
			$0.quantity = "\(order.quantity.value)"
			$0.filled = "\(order.filledQty.value)"
			if let avg = order.avgPx { $0.avgPx = "\(avg)" }
		}
	}

	static func makeStrategy(_ strategy: StrategySnapshot) -> Nt_Strategy {
		Nt_Strategy.with {
			$0.id = strategy.id.rawValue
			$0.stage = strategy.stage ?? ""
			switch strategy.state {
			case .ready: $0.state = "ready"
			case .running: $0.state = "running"
			case .stopping: $0.state = "stopping"
			case .stopped: $0.state = "stopped"
			case .faulted: $0.state = "faulted"
			}
		}
	}

	// MARK: Equity curve

	static func makeEquityCurve(_ curve: EquityCurve) -> Nt_EquityCurveReply {
		Nt_EquityCurveReply.with {
			$0.account = curve.accountId.rawValue
			$0.sequence = curve.sequence
			$0.points = curve.points.map(makeEquityPoint)
			$0.closedTrades = curve.closedTrades.map(makeClosedTrade)
			$0.trades = curve.closedTrades.map { position in
				Nt_TradeFills.with {
					$0.positionID = position.id.rawValue
					$0.cycle = Int64(position.cycle)
					$0.instrument = position.instrumentId.description
					$0.fillsJson = position.fills.map { json($0) }
					if let mark = position.mark { $0.markJson = json(mark) }
				}
			}
			$0.instrumentsJson = curve.instruments.map { json($0) }
		}
	}

	static func makeEquityPoint(_ update: EquityUpdate) -> Nt_EquityPoint {
		Nt_EquityPoint.with {
			$0.tsEvent = update.tsEvent
			if let equity = update.equity {
				$0.equity = "\(equity.amount)"
				$0.currency = equity.currency.code
			}
			$0.byCurrency = update.byCurrency.map { money in Nt_Amount.with { $0.amount = "\(money.amount)"; $0.currency = money.currency.code } }
			$0.quality = "\(update.quality)"
			$0.updateJson = json(update)
		}
	}

	static func makeClosedTrade(_ position: Position) -> Nt_ClosedTrade {
		Nt_ClosedTrade.with {
			$0.positionID = position.id.rawValue
			$0.strategy = position.strategyId.rawValue
			$0.instrument = position.instrumentId.description
			$0.entry = position.entry.rawValue
			$0.peakQuantity = "\(position.peakQty)"
			$0.avgPxOpen = "\(position.avgPxOpen)"
			$0.avgPxClose = position.avgPxClose.map { "\($0)" } ?? ""
			$0.realizedPnl = "\(position.realizedPnl.amount)"
			$0.currency = position.realizedPnl.currency.code
			$0.tsOpened = position.tsOpened
			$0.tsClosed = position.tsClosed ?? 0
		}
	}

	// MARK: Events

	static func makeEvent(_ event: NodeEvent) -> Nt_Event {
		var kind = ""
		var subject = ""
		var text = ""
		var payload = ""
		var account = ""
		var positionKind = ""

		switch event.payload {
		case .account(let state):
			kind = "account"
			subject = state.accountId.rawValue
			account = state.accountId.rawValue
			text = "\(state.accountId): " + state.balances
				.map { "\($0.currency.code) total \($0.total.amount) locked \($0.locked.amount)" }
				.joined(separator: ", ")
			payload = json(state)
		case .order(let order):
			kind = "order"
			account = order.asFilled?.accountId.rawValue ?? ""
			subject = order.header.strategyId.rawValue
			text = orderText(order)
			payload = json(order)
		case .position(let position):
			kind = "position"
			subject = position.strategyId.rawValue
			account = position.accountId.rawValue
			positionKind = position.kind.rawValue
			text = "\(position.strategyId) \(position.instrumentId): \(position.kind.rawValue) \(position.side.rawValue) "
				+ "\(position.quantity.value) at \(position.avgPxOpen), realized \(position.realizedPnl.amount) "
				+ position.realizedPnl.currency.code
		case .equity(let update):
			kind = "equity"
			subject = update.accountId.rawValue
			account = update.accountId.rawValue
			text = "\(update.accountId) \(Report.time(update.tsEvent)): equity "
				+ (update.equity.map { "\($0.amount) \($0.currency.code)" }
					?? update.byCurrency.map { "\($0.amount) \($0.currency.code)" }.joined(separator: ", "))
				+ (update.quality == .fresh ? "" : " (\(update.quality))")
			payload = json(update)
		case .valuationQuality(let change):
			kind = "valuation_quality"
			subject = change.accountId.rawValue
			text = "\(change.accountId): valuation \(change.previous) -> \(change.quality), "
				+ "\(change.staleInstruments.count) stale, \(change.unpricedInstruments.count) unpriced"
		case .note(let note):
			kind = "note"
			subject = note.strategy.rawValue
			text = note.text
		case .engineError(let error):
			kind = "error"
			subject = error.component
			text = error.message
		case .nodeState(let state):
			kind = "node_state"
			text = state.rawValue
		case .adapterStatus(let status):
			kind = "connection"
			subject = "\(status.source).\(status.link)"
			text = "\(status.source) \(status.link): \(status.kind)" + (status.detail.isEmpty ? "" : " (\(status.detail))")
			payload = json(status)
		}

		return Nt_Event.with {
			$0.sequence = event.sequence
			$0.tsEvent = event.tsEvent
			$0.kind = kind
			$0.subject = subject
			$0.text = text
			$0.payloadJson = payload
			$0.account = account
			$0.positionKind = positionKind
		}
	}

	private static func orderText(_ event: OrderEvent) -> String {
		let header = event.header
		let who = "\(header.strategyId) \(header.clientOrderId) \(header.instrumentId)"
		switch event.kind {
		case .initialized(let terms): return "\(who): initialized \(terms.side.rawValue) \(terms.quantity.value)"
		case .denied(let reason): return "\(who): denied, \(reason)"
		case .emulated: return "\(who): emulated"
		case .released: return "\(who): released"
		case .submitted: return "\(who): submitted"
		case .accepted: return "\(who): accepted"
		case .rejected(let reason): return "\(who): rejected, \(reason)"
		case .pendingUpdate: return "\(who): update pending"
		case .pendingCancel: return "\(who): cancel pending"
		case .updated(let quantity, let price, _):
			return "\(who): updated, quantity \(quantity.value)" + (price.map { ", price \($0.value)" } ?? "")
		case .modifyRejected(let reason): return "\(who): modify rejected, \(reason)"
		case .modifyDenied(let reason): return "\(who): modify denied, \(reason)"
		case .cancelRejected(let reason): return "\(who): cancel rejected, \(reason)"
		case .canceled: return "\(who): canceled"
		case .expired: return "\(who): expired"
		case .triggered: return "\(who): triggered"
		case .filled(let fill):
			return "\(who): filled \(fill.side.rawValue) \(fill.lastQty.value) at \(fill.lastPx.value)"
		}
	}

	/// The engine's own event as JSON; empty if it cannot be encoded.
	private static func json(_ value: some Encodable) -> String {
		let encoder = JSONEncoder()
		encoder.outputFormatting = [.sortedKeys]
		guard let data = try? encoder.encode(value) else { return "" }
		return String(decoding: data, as: UTF8.self)
	}
}
