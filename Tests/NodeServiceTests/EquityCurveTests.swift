//
//  EquityCurveTests.swift
//
//  The equity curve over the service (the library's tearsheet-design decision 11): the points and the closed trades with
//  their fills and instruments, rebuilt by the client as the node has them.
//

import Foundation
import GRPCCore
import GRPCInProcessTransport
import NautilusTrader
import NautilusTraderControl
import Testing
@testable import NodeService

private let aapl = InstrumentId(symbol: "AAPL", venue: "XNAS", quote: "USD")
private let hour: UInt64 = 3_600_000_000_000
/// 2026-01-01 00:00 UTC.
private let start: UInt64 = 1_767_225_600_000_000_000

/// Buys 2 at the first quote, sells 3 at the third (short 1, a flip), buys 1 at the fifth.
private final class Trader: Strategy {
	let id: StrategyId = "S-001"
	private var quotes = 0

	func onStart(_ context: TradingContext) {
		try? context.subscribeQuotes(aapl) { [weak self] _ in
			guard let self else { return }
			self.quotes += 1
			let order: (OrderSide, Decimal)? = switch self.quotes {
			case 1: (.buy, 2)
			case 3: (.sell, 3)
			case 5: (.buy, 1)
			default: nil
			}
			guard let (side, size) = order else { return }
			try? context.submit(context.makeOrder(OrderTerms(side: side, kind: .market, quantity: Quantity(size, precision: 0)),
												  instrument: aapl))
		}
	}
}

/// A kernel after a backtest with three round trips' worth of trading (two closed cycles).
private func tradedKernel() async throws -> Kernel {
	var config = KernelConfig(traderId: "TESTER-001")
	config.portfolio = PortfolioConfig(equityCurveInterval: .seconds(3_600))
	let kernel = try Kernel(config: config, clock: TestClock(startNs: start))
	let usd = Currency(code: "USD", precision: 2)
	await kernel.add(instrument: .equity(Equity(spec: InstrumentSpec(
		id: aapl, rawSymbol: "AAPL", assetClass: .equity, instrumentClass: .spot, quoteCurrency: usd, baseCurrency: nil,
		settlementCurrency: usd, isInverse: false, pricePrecision: 2, sizePrecision: 0,
		priceIncrement: Price(Decimal(string: "0.01")!, precision: 2), sizeIncrement: Quantity(1, precision: 0), multiplier: 1))))
	try await kernel.addExecutionClient(make: SimulatedExchange.factory(SimulatedExchangeConfig(
		venue: "XNAS", accountType: .margin, baseCurrency: usd, startingBalances: [Money(10_000, usd)])))
	try await kernel.register(strategy: Trader())
	let mids: [Decimal] = [100, Decimal(string: "101.37")!, Decimal(string: "102.11")!, Decimal(string: "99.53")!, 98, 98]
	try await kernel.runBacktest(mids.enumerated().map { i, mid in
		let ts = start + UInt64(i) * hour + 1
		return .quote(QuoteTick(instrumentId: aapl, bid: Price(mid, precision: 2), ask: Price(mid, precision: 2),
								bidSize: Quantity(100, precision: 0), askSize: Quantity(100, precision: 0), tsEvent: ts, tsInit: ts))
	})
	return kernel
}

@Suite("Equity curve over the service")
struct EquityCurveServiceTests {

	@Test(.timeLimit(.minutes(1)))
	func theClientRebuildsTheCurveAndTheTradesAsTheNodeHasThem() async throws {
		let kernel = try await tradedKernel()
		let local = try #require(await kernel.equityCurve(for: "XNAS-001"))
		#expect(local.closedTrades.count == 2)                       // the flip ended the first cycle

		let transport = InProcessTransport()
		let reply = try await withGRPCServer(
			transport: transport.server, services: [ControlService(control: NodeControl(kernel: kernel), policy: WatchPolicy())]
		) { _ in
			try await withGRPCClient(transport: transport.client) { client in
				try await Nt_Control.Client(wrapping: client).equityCurve(Nt_EquityCurveRequest.with { $0.account = "XNAS-001" })
			}
		}
		#expect(reply.trades.count == 2 && reply.instrumentsJson.count == 1)
		#expect(reply.closedTrades.count == 2)                       // the summary is still sent

		let remote = try NodeClient.equityCurve(from: reply)
		#expect(remote.accountId == local.accountId && remote.sequence == local.sequence)
		#expect(remote.points == local.points)
		#expect(remote.instruments.map(\.id) == [aapl])
		#expect(remote.closedTrades.map(\.id) == local.closedTrades.map(\.id))
		#expect(remote.closedTrades.map(\.realizedPnl) == local.closedTrades.map(\.realizedPnl))
		#expect(remote.closedTrades.map(\.avgPxOpen) == local.closedTrades.map(\.avgPxOpen))
		#expect(remote.closedTrades.map(\.avgPxClose) == local.closedTrades.map(\.avgPxClose))
		#expect(remote.closedTrades.map(\.realizedReturn) == local.closedTrades.map(\.realizedReturn))
		#expect(remote.closedTrades.map(\.entry) == local.closedTrades.map(\.entry))
		#expect(Set(remote.closedTrades.map(\.entry)) == [.buy, .sell])   // the long, and the short the flip opened
		// The library's report from the rebuilt trades equals the one from the node's own.
		let equity = { (curve: EquityCurve) in
			curve.points.compactMap { p in p.equity.map { EquityPoint(ts: p.tsEvent, equity: NSDecimalNumber(decimal: $0.amount).doubleValue) } }
		}
		#expect(PerformanceReport(equity: equity(remote), positions: remote.closedTrades).trades.map(\.realizedPnl)
			== PerformanceReport(equity: equity(local), positions: local.closedTrades).trades.map(\.realizedPnl))
	}

	@Test func aPointWithoutJSONIsReadFromItsText() throws {
		let reply = Nt_EquityCurveReply.with {
			$0.account = "XNAS-001"
			$0.sequence = 9
			$0.points = [Nt_EquityPoint.with {
				$0.tsEvent = 5; $0.equity = "10012.34"; $0.currency = "USD"; $0.quality = "stale"
				$0.byCurrency = [Nt_Amount.with { $0.amount = "10012.34"; $0.currency = "USD" }]
			}]
		}
		let curve = try NodeClient.equityCurve(from: reply)
		#expect(curve.points.first?.equity?.amount == Decimal(string: "10012.34"))
		#expect(curve.points.first?.quality == .stale && curve.closedTrades.isEmpty)
	}
}
