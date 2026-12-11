// swift-tools-version: 6.4

import PackageDescription

let package = Package(
	name: "nautilus-node-service",
	platforms: [
		.macOS(.v26)
	],
	products: [
		.library(name: "NodeService", targets: ["NodeService"]),
	],
	dependencies: [
		// To work against a local checkout instead: .package(path: "../nautilus-trader-swift")
		.package(url: "https://github.com/stensoosaar/nautilus-trader-swift.git", branch: "main"),
		// gRPC Swift 2. The build plugin of grpc-swift-protobuf generates the stubs from the .proto and
		// brings its own protoc, so nothing has to be installed.
		.package(url: "https://github.com/grpc/grpc-swift-2.git", from: "2.0.0"),
		.package(url: "https://github.com/grpc/grpc-swift-nio-transport.git", from: "2.0.0"),
		.package(url: "https://github.com/grpc/grpc-swift-protobuf.git", from: "2.4.0"),
	],
	targets: [
		/// The control service of a node: the gRPC server that maps the library's `NodeControl` (info, status, watch,
		/// equity curve, stop) onto `nt.proto`, the client behind `nt status`, `nt watch` and `nt stop`, the node's
		/// address, and the text a client prints (`Report`). The generated types stay internal; the public API is plain
		/// Swift.
		.target(
			name: "NodeService",
			dependencies: [
				.product(name: "NautilusTrader", package: "nautilus-trader-swift"),
				.product(name: "NautilusTraderControl", package: "nautilus-trader-swift"),
				.product(name: "GRPCCore", package: "grpc-swift-2"),
				.product(name: "GRPCNIOTransportHTTP2", package: "grpc-swift-nio-transport"),
				.product(name: "GRPCProtobuf", package: "grpc-swift-protobuf"),
			],
			swiftSettings: [
				.enableUpcomingFeature("ApproachableConcurrency"),
			],
			plugins: [
				.plugin(name: "GRPCProtobufGenerator", package: "grpc-swift-protobuf"),
			]
		),
		.testTarget(
			name: "NodeServiceTests",
			dependencies: [
				"NodeService",
				.product(name: "NautilusTrader", package: "nautilus-trader-swift"),
				.product(name: "NautilusTraderControl", package: "nautilus-trader-swift"),
				.product(name: "GRPCCore", package: "grpc-swift-2"),
				.product(name: "GRPCInProcessTransport", package: "grpc-swift-2"),
			],
			swiftSettings: [
				.enableUpcomingFeature("ApproachableConcurrency"),
			]
		),
	]
)
