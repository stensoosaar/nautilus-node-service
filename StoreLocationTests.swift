//
//  StoreLocationTests.swift
//
//  What `--store` can be: the name of a store kept in the nt home, or a path.
//

import Foundation
import Testing
@testable import NodeService

@Suite("Store location")
struct StoreLocationTests {

	private let home = URL(fileURLWithPath: "/tmp/nt-home", isDirectory: true)

	@Test func aNameIsAFileInTheStoresFolderOfTheHome() {
		#expect(StoreLocation.url(for: "default", home: home).path == "/tmp/nt-home/stores/default.duckdb")
		#expect(StoreLocation.url(for: "paper-eu", home: home).path == "/tmp/nt-home/stores/paper-eu.duckdb")
		#expect(StoreLocation.defaultName == "default")
	}

	@Test func aPathIsTakenAsItIs() {
		#expect(StoreLocation.url(for: "/data/x.duckdb", home: home).path == "/data/x.duckdb")
		// A relative path is relative to the current folder.
		#expect(StoreLocation.url(for: "x.duckdb", home: home).path == URL(fileURLWithPath: "x.duckdb").path)
		#expect(StoreLocation.url(for: "sub/store", home: home).lastPathComponent == "store")
	}

	@Test func aTildeIsExpanded() {
		let url = StoreLocation.url(for: "~/stores/x.duckdb", home: home)
		#expect(!url.path.contains("~"))
		#expect(url.path.hasSuffix("/stores/x.duckdb"))
	}

	@Test func whatIsAPathAndWhatIsAName() {
		#expect(!StoreLocation.isPath("default"))
		#expect(StoreLocation.isPath("a/b"))
		#expect(StoreLocation.isPath("x.duckdb"))
		#expect(StoreLocation.isPath("~"))
	}

	@Test func aNameNeedsNoFolderAndABadNameIsRefused() {
		#expect(StoreLocation.problem(with: "default", home: home) == nil)
		#expect(StoreLocation.problem(with: "", home: home) != nil)
		#expect(StoreLocation.problem(with: ".hidden", home: home) != nil)
	}

	@Test func aPathNeedsItsFolderAndMustNotBeAFolder() throws {
		let directory = FileManager.default.temporaryDirectory.appendingPathComponent("nt-store-\(UUID().uuidString)", isDirectory: true)
		try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
		defer { try? FileManager.default.removeItem(at: directory) }

		#expect(StoreLocation.problem(with: directory.appendingPathComponent("new.duckdb").path, home: home) == nil)
		#expect(StoreLocation.problem(with: directory.appendingPathComponent("missing/new.duckdb").path, home: home)?.contains("does not exist") == true)
		#expect(StoreLocation.problem(with: directory.path + "/", home: home)?.contains("is a folder") == true)
	}
}
