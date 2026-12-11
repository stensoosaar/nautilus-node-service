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

	@Test func theStoresWithANameAreInTheStoresFolderOfTheHome() {
		#expect(StoreLocation.directory(home: home).path == "/tmp/nt-home/stores")
		#expect(StoreLocation.defaultName == "default")
	}

	@Test func whatIsAPathAndWhatIsAName() {
		#expect(!StoreLocation.isPath("default"))
		#expect(!StoreLocation.isPath("paper-eu"))
		#expect(StoreLocation.isPath("a/b"))
		#expect(StoreLocation.isPath("x.duckdb"))
		#expect(StoreLocation.isPath("~"))
	}

	@Test func aNameStaysAName() {
		#expect(StoreLocation.choice(for: "default") == .named("default"))
	}

	@Test func aPathIsTakenAsItIs() {
		#expect(StoreLocation.choice(for: "/data/x.duckdb") == .file(URL(fileURLWithPath: "/data/x.duckdb")))
		// A relative path is relative to the current folder.
		#expect(StoreLocation.choice(for: "x.duckdb") == .file(URL(fileURLWithPath: "x.duckdb")))
	}

	@Test func aTildeIsExpanded() throws {
		guard case .file(let url) = StoreLocation.choice(for: "~/stores/x.duckdb") else {
			Issue.record("a path was expected")
			return
		}
		#expect(!url.path.contains("~"))
		#expect(url.path.hasSuffix("/stores/x.duckdb"))
	}

	@Test func aPathNeedsItsFolderAndMustNotBeAFolder() throws {
		let directory = FileManager.default.temporaryDirectory.appendingPathComponent("nt-store-\(UUID().uuidString)", isDirectory: true)
		try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
		defer { try? FileManager.default.removeItem(at: directory) }

		#expect(StoreLocation.problem(withPath: directory.appendingPathComponent("new.duckdb").path) == nil)
		#expect(StoreLocation.problem(withPath: directory.appendingPathComponent("missing/new.duckdb").path)?.contains("does not exist") == true)
		#expect(StoreLocation.problem(withPath: directory.path + "/")?.contains("is a folder") == true)
		// A name has no folder to check.
		#expect(StoreLocation.problem(withPath: "default") == nil)
	}
}
