//
//  ControlService.swift
//
//  The gRPC service of nt.proto on top of `NodeControl`. It holds nothing of its own: status asks
//  the kernel, watch iterates a `NodeWatch` (each watcher has its own queue, so a slow connection
//  never slows the kernel; the policy for one that cannot keep up is `WatchPolicy`), stop asks the
//  kernel to stop.
//

import Foundation
import GRPCCore
import NautilusTrader
import NautilusTraderControl

struct ControlService: Nt_Control.SimpleServiceProtocol {
	let control: NodeControl
	let policy: WatchPolicy

	func status(request: Nt_StatusRequest, context: ServerContext) async throws -> Nt_Snapshot {
		Mapping.makeSnapshot(await control.snapshot(), info: control.info)
	}

	func equityCurve(request: Nt_EquityCurveRequest, context: ServerContext) async throws -> Nt_EquityCurveReply {
		guard let curve = await control.equityCurve(for: AccountId(rawValue: request.account)) else {
			throw RPCError(code: .notFound, message: "the node has no account \(request.account)")
		}
		return Mapping.makeEquityCurve(curve)
	}

	func watch(request: Nt_WatchRequest, response: RPCWriter<Nt_WatchItem>, context: ServerContext) async throws {
		let watch = await control.watch(policy)
		// The handler waits for the node's next event, not for the client: when the client is gone (or
		// the server shuts down) nothing wakes it until an event comes, so the RPC's cancellation ends the watch.
		try await withRPCCancellationHandler {
			do {
				for try await item in watch {
					try await response.write(Mapping.makeItem(item, info: control.info))
				}
			} catch let error as WatchError {
				switch error {
				case .tooSlow(let reason):
					throw RPCError(code: .resourceExhausted, message: "watcher disconnected: \(reason)")
				}
			}
		} onCancelRPC: {
			watch.cancel()
		}
	}

	func stop(request: Nt_StopRequest, context: ServerContext) async throws -> Nt_StopReply {
		let delay: Duration = request.postStopDelayMs == 0 ? .seconds(10) : .milliseconds(Int(request.postStopDelayMs))
		switch await control.perform(.stop(postStopDelay: delay)) {
		case .accepted:
			return Nt_StopReply.with { $0.accepted = true }
		case .rejected(let reason):
			return Nt_StopReply.with { $0.reason = reason }
		}
	}
}
