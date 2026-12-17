#!/usr/bin/env swift
// [T-bka-engine-config-uaf] 1.16(1)/(3) background crashes at
// `audioEngine?.isRunning` in BackgroundKeepAliveManager.reviveSilentAudioIfDead
// (`-[_NSTimerBlockTarget isRunning]: unrecognized selector`, SIGSEGV in
// objc_msgSend) and at `note.object` in the AVAudioEngineConfigurationChange
// sink (SIGSEGV in objc_retain): a configuration-change notification held
// across a main-queue hop named a keep-alive engine that had been freed.
// These checks pin the shape of the fix: the notification is never kept or
// read, it is filtered by the engine, and the observer goes before the engine.
//
// Run: swift BKAEngineConfigObserverTests.swift
import Foundation

var failures = 0
func check(_ label: String, _ cond: Bool) {
    print(cond ? "  ✅ \(label)" : "  ❌ \(label)")
    if !cond { failures += 1 }
}
let ios = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
let src = (try? String(contentsOf: ios.appendingPathComponent("Agent/Background/BackgroundKeepAliveManager.swift"),
                       encoding: .utf8)) ?? ""
func slice(_ from: String, _ to: String) -> String {
    guard let a = src.range(of: from), let b = src.range(of: to, range: a.upperBound..<src.endIndex) else { return "" }
    return String(src[a.lowerBound..<b.upperBound])
}

print("▶️  keep-alive silent audio uses AVAudioPlayer (no AVAudioEngine / config-change UAF / libEmbeddedSystemAUs SIGBUS)")
check("source located", !src.isEmpty)
check("no Combine publisher for AVAudioEngineConfigurationChange",
      !src.contains("publisher(for: .AVAudioEngineConfigurationChange)"))
check("no note.object read for the engine", !src.contains("note.object as? AVAudioEngine"))
check("no AVAudioEngine instantiated in BackgroundKeepAliveManager",
      !src.contains("AVAudioEngine()") && !src.contains("AVAudioPlayerNode()"))
check("uses AVAudioPlayer with prebuilt silentWavData and infinite loop",
      src.contains("AVAudioPlayer(data: Self.silentWavData")
      && src.contains("player.numberOfLoops = -1"))
check("waits for AudioSessionCoordinator pending applies before starting playback",
      src.contains("AudioSessionCoordinator.shared.begin(.backgroundKeepAlive)")
      && src.contains("AudioSessionCoordinator.shared.waitForPendingApplies("))

let release = slice("private func releaseSilentEngine() {", "silentAudioPlayer = nil")
check("release stops and drops the player",
      release.contains("silentAudioPlayer?.stop()") && release.contains("silentAudioPlayer = nil"))
check("the silent player is dropped only in releaseSilentEngine",
      src.components(separatedBy: "silentAudioPlayer = nil").count - 1 == 1)

// Repo-wide: the same trap anywhere else. A notification whose `object` is an
// AVFoundation object that can be freed (an engine, a player item, a capture
// session) must not be taken through a Combine publisher, which may hold the
// notification past the object's lifetime, and its `object` must not be cast
// back to that class; filter by the object at registration instead. Notes
// posted by the AVAudioSession singleton are fine and are not matched.
print("\n▶️  repo-wide: no notification that names a freeable AV object is kept or read")
let objectPostedAVNames = ["AVAudioEngineConfigurationChange", "AVPlayerItem", "AVCaptureSession",
                           "AVAudioPlayerNode", "AVAssetExport"]
var offenders: [String] = []
if let walker = FileManager.default.enumerator(at: ios, includingPropertiesForKeys: nil) {
    for case let url as URL in walker {
        let path = url.path
        if path.contains("/build/") || path.contains("/MinisTests/") { continue }
        guard url.pathExtension == "swift", let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
        for (i, line) in text.components(separatedBy: "\n").enumerated() {
            let code = line.components(separatedBy: "//").first ?? ""
            let rel = path.replacingOccurrences(of: ios.path + "/", with: "")
            if code.range(of: #"\.object as[?!] *AV"#, options: .regularExpression) != nil {
                offenders.append("\(rel):\(i + 1) casts note.object to an AV class")
            }
            if code.contains("publisher(for: ."), objectPostedAVNames.contains(where: { code.contains($0) }) {
                offenders.append("\(rel):\(i + 1) Combine publisher for an AV-object notification")
            }
        }
    }
}
offenders.forEach { print("     \($0)") }
check("no offenders (\(offenders.count))", offenders.isEmpty)

print(failures == 0 ? "\n✅ ALL PASSED" : "\n❌ \(failures) FAILED")
exit(failures == 0 ? 0 : 1)
