# nautilus-node-service

The gRPC control service of a [nautilus-trader-swift](https://github.com/stensoosaar/nautilus-trader-swift) node: `nt.proto`, the
server that maps the library's `NodeControl` onto it (status, watch, equity curve, stop), the client, and the text a client
prints. `nt serve` / `nt start` serve a node with it; `nt status`, `nt watch` and `nt stop` are its clients
([nautilus-cli](https://github.com/stensoosaar/nautilus-cli)).

```swift
.package(url: "https://github.com/stensoosaar/nautilus-node-service.git", branch: "main"),
// ...
.product(name: "NodeService", package: "nautilus-node-service"),
```

Moved out of nautilus-cli with its history (package-structure task N1).
