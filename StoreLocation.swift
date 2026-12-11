//
//  StoreLocation.swift
//
//  What `--store` says, before a store is opened. The value is a name or a path:
//    - a name (no `/`, no `~`, not ending in `.duckdb`) is a store of the library by name
//      (`DuckDBCacheStore(name:directory:)`), kept in `directory()`: `stores` under the nt home
//      (`$NT_HOME`, else `~/.nt`, the folder of the node's log and process record);
//    - anything else is a file of the caller's, `~` expanded, relative to the current folder.
//  The default is the store called `default`. Which names are acceptable is the library's business
//  (`DuckDBCacheStore.problem(withName:)`); this decides which of the two a value is, and checks a path.
//

import Foundation

public enum StoreLocation {

	/// The store a run keeps when `--store` is not given.
	public static let defaultName = "default"

	/// What `--store` named.
	public enum Choice: Sendable, Equatable {
		case named(String)
		case file(URL)
	}

	/// The run catalog `nt` keeps when `--catalog` is not given (`DuckDBRunCatalog`, `docs/backtest-design.md` 5.25).
	public static let defaultCatalog = "catalog"

	/// Where run catalogs are kept: the nt home itself (`<home>/<catalog>.duckdb`, its runs in `<home>/<catalog>-runs/`).
	public static func catalogDirectory(home: URL? = nil) -> URL {
		home ?? NodeFiles.defaultHome()
	}

	/// Where runs are written as Parquet folders (`nt export`, the end of `nt backtest`, a live node when it stops):
	/// `<home>/exports/<run id or store name>/` (docs/tearsheet-design.md, P3).
	public static func exportDirectory(for name: String, home: URL? = nil) -> URL {
		(home ?? NodeFiles.defaultHome()).appendingPathComponent("exports", isDirectory: true)
			.appendingPathComponent(name, isDirectory: true)
	}

	/// Where the stores with a name are kept.
	public static func directory(home: URL? = nil) -> URL {
		(home ?? NodeFiles.defaultHome()).appendingPathComponent("stores", isDirectory: true)
	}

	/// True when `text` is a path and not the name of a store.
	public static func isPath(_ text: String) -> Bool {
		text.contains("/") || text.hasSuffix(".duckdb") || text.hasPrefix("~")
	}

	public static func choice(for text: String) -> Choice {
		isPath(text) ? .file(URL(fileURLWithPath: (text as NSString).expandingTildeInPath)) : .named(text)
	}

	/// Why the path `text` cannot be a store file, nil when it can: its folder is missing, or it is a
	/// folder. (A name's folder is made when the store is opened.)
	public static func problem(withPath text: String) -> String? {
		guard case .file(let file) = choice(for: text) else { return nil }
		var isDirectory: ObjCBool = false
		let folder = file.deletingLastPathComponent().path
		guard FileManager.default.fileExists(atPath: folder, isDirectory: &isDirectory), isDirectory.boolValue else {
			return "the folder of --store \(text) does not exist."
		}
		if FileManager.default.fileExists(atPath: file.path, isDirectory: &isDirectory), isDirectory.boolValue {
			return "--store \(text) is a folder: give a file name."
		}
		return nil
	}
}
