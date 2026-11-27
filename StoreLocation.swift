//
//  StoreLocation.swift
//
//  Where the cache store of a run is (`--store`). The value is a name or a path:
//    - a name (no `/`, not ending in `.duckdb`) is `<name>.duckdb` in `stores` under the nt home
//      (`$NT_HOME`, else `~/.nt`, the folder of the node's log and process record);
//    - anything else is a path, `~` expanded, relative to the current folder.
//  The default is the store called `default`.
//

import Foundation

public enum StoreLocation {

	/// The store a run keeps when `--store` is not given.
	public static let defaultName = "default"

	/// Where the stores with a name are kept.
	public static func directory(home: URL? = nil) -> URL {
		(home ?? NodeFiles.defaultHome()).appendingPathComponent("stores", isDirectory: true)
	}

	/// True when `text` is a path and not the name of a store.
	public static func isPath(_ text: String) -> Bool {
		text.contains("/") || text.hasSuffix(".duckdb") || text.hasPrefix("~")
	}

	/// The file of the store `text` names. Nothing is created.
	public static func url(for text: String, home: URL? = nil) -> URL {
		if isPath(text) {
			return URL(fileURLWithPath: (text as NSString).expandingTildeInPath)
		}
		return directory(home: home).appendingPathComponent(text + ".duckdb")
	}

	/// Why `text` cannot be a store, nil when it can: a name that is only dots, a path whose folder is
	/// missing, a path that is a folder.
	public static func problem(with text: String, home: URL? = nil) -> String? {
		if text.isEmpty { return "give a store name or a file." }
		let file = url(for: text, home: home)
		if !isPath(text) {
			return text.hasPrefix(".") ? "a store name does not start with a dot: \(text)" : nil
		}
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
