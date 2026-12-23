// Execute with scripts/test_sideload_storage.sh, against the production path resolver.
import Foundation
let fm = FileManager.default
let testRoot = fm.temporaryDirectory.appendingPathComponent("minis-storage-\(UUID().uuidString)", isDirectory: true)
defer { try? fm.removeItem(at: testRoot) }
func MinisHomeDirectory() -> String { testRoot.path }
func MinisLibraryDirectory() -> String { testRoot.appendingPathComponent("Library").path }
func MinisDocumentsDirectory() -> String { testRoot.appendingPathComponent("Documents").path }
func MinisApplicationSupportDirectory() -> String { testRoot.appendingPathComponent("Library/Application Support").path }
func MinisCachesDirectory() -> String { testRoot.appendingPathComponent("Library/Caches").path }
let old = testRoot.appendingPathComponent("Library/AppGroupFallback/group.com.minismod", isDirectory: true)
let marker = old.appendingPathComponent("MinisFileProvider/shared/MMTest/check.txt")
let normal = testRoot.appendingPathComponent("AppGroup", isDirectory: true)
let fresh = CommandLine.arguments.contains("--fresh")
if !fresh {
    try fm.createDirectory(at: marker.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("MinisMod-OK".utf8).write(to: marker)
}
let resolved = AppDirectories.minisDataRoot
#if MINIS_SIDELOAD
precondition(resolved.path == old.path)
precondition(!fm.fileExists(atPath: normal.path))
#else
precondition(resolved.path == normal.path) // macOS/Linux test branch
#endif
precondition(fm.fileExists(atPath: resolved.path))
if !fresh {
    let text = try String(contentsOf: marker, encoding: .utf8)
    precondition(text == "MinisMod-OK")
}
print("storage ok fresh=\(fresh)")
