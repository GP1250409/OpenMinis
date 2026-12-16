#!/usr/bin/env swift
// [T-log-redaction] Tests for Shared/LogRedaction.swift and its call sites.
//
// Compiles the SHIPPING LogRedaction.swift with swiftc and checks:
//   [1] secrets are reduced to their length; credential headers are recognised
//   [2] a body becomes "N bytes, head: …" - at most bodyHeadChars characters,
//       one line, sk-/Bearer tokens scrubbed, multi-byte text not split
//   [3] source guards: no request-body pretty dump and no token prefix left in
//       the provider log lines that used to print them
//
// Run: swift LogRedactionTests.swift
import Foundation

let ios = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()
func source(_ rel: String) -> String { (try? String(contentsOf: ios.appendingPathComponent(rel), encoding: .utf8)) ?? "" }

var failures = 0
func check(_ label: String, _ ok: Bool) {
    if ok { print("  ✅ \(label)") } else { print("  ❌ \(label)"); failures += 1 }
}
func run(_ exe: String, _ args: [String]) -> (Int32, String) {
    let p = Process(); p.executableURL = URL(fileURLWithPath: exe); p.arguments = args
    let pipe = Pipe(); p.standardOutput = pipe; p.standardError = pipe
    do { try p.run() } catch { return (-1, "\(error)") }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return (p.terminationStatus, String(decoding: data, as: UTF8.self))
}

let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("logredact-\(UUID().uuidString)")
try! FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: tmp) }
let main = tmp.appendingPathComponent("main.swift")
try! #"""
import Foundation
#if canImport(Darwin)
import Darwin.Mach
func currentFootprintMB() -> Int {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(
        MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size
    )
    let kr = withUnsafeMutablePointer(to: &info) { ptr in
        ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
        }
    }
    return kr == KERN_SUCCESS ? Int(info.phys_footprint / (1024 * 1024)) : -1
}
#else
func currentFootprintMB() -> Int { -1 }
#endif

func out(_ k: String, _ v: String) { print("\(k)\t\(v.replacingOccurrences(of: "\n", with: "\\n"))") }
let token = "sk-ant-oat01-ABCDEFGHIJKLMNOPQRSTUV0123456789"
out("SECRET", LogRedaction.secret(token))
out("H_AUTH", LogRedaction.headerLine("Authorization", "Bearer " + token))
out("H_GOOG", LogRedaction.headerLine("x-goog-api-key", "AIzaSyDUMMYKEY0123456789"))
out("H_XAPI", LogRedaction.headerLine("X-Api-Key", "abc123"))
out("H_COOKIE", LogRedaction.headerLine("Cookie", "sid=1"))
out("H_CT", LogRedaction.headerLine("Content-Type", "application/json"))
out("H_UA", LogRedaction.headerLine("User-Agent", "claude-cli/2.1.280"))
let big = "{\"max_tokens\":128000,\"messages\":[{\"role\":\"user\",\"content\":\"" + String(repeating: "x", count: 5000) + "\"}]}"
out("BODY_BIG", LogRedaction.bodySummary(Data(big.utf8)))
out("BODY_SMALL", LogRedaction.bodySummary(Data("{\"a\":1}".utf8)))
out("BODY_NIL", LogRedaction.bodySummary(nil))
let withToken = "{\"auth\":\"Bearer " + token + "\",\n\"k\":\"" + token + "\"}"
out("BODY_TOKEN", LogRedaction.bodySummary(Data(withToken.utf8)))
let cjk = String(repeating: "你好世界", count: 100)
out("BODY_CJK", LogRedaction.bodySummary(Data(cjk.utf8)))
out("SCRUB", LogRedaction.scrubTokens("key sk-proj-abc123XYZ and Bearer eyJhbGciOi.payload.sig end"))

// [4] Streaming boundary tests: cross-chunk UTF-8, ultra-long lines, carryover secrets,
// multi-line body omission parity, cancellation cleanup, and bounded-memory 32 MiB stress.
let fm = FileManager.default
let sdir = fm.temporaryDirectory.appendingPathComponent("stream-\(UUID().uuidString)")
try! fm.createDirectory(at: sdir, withIntermediateDirectories: true)
defer { try? fm.removeItem(at: sdir) }

// 4a. Parity + cross-chunk UTF-8 with tiny chunkSize=17 & maxLineBytes=48
let parityInput = """
[10:00:00] 2026-12-16 10:00:00 [Info] 你好世界🚀🔥普通日志行
[10:00:01] 2026-12-16 10:00:01 [Auth] Authorization: Bearer \(token)
[10:00:02] 2026-12-16 10:00:02 [Net] GET https://api.example.com/v1/items?secret=1&tok=2 by alice@example.com from /Users/jane.doe/dev
[10:00:03] 2026-12-16 10:00:03 [Provider] 📤 Anthropic Request Body (1234 bytes):
  {"messages":[{"role":"user","content":"private chat payload 你好🚀"}]}
  extra line 2
[10:00:04] 2026-12-16 10:00:04 [Done] key=\(token) home=\(NSHomeDirectory())/Library/Logs/x.log
"""
let paritySrc = sdir.appendingPathComponent("parity.log")
let parityDst = sdir.appendingPathComponent("parity.out.log")
try! Data(parityInput.utf8).write(to: paritySrc)
let parityOK = try! LogRedaction.sanitizeLogFile(
    from: paritySrc,
    to: parityDst,
    chunkSize: 17,
    maxLineBytes: max(64, NSHomeDirectory().utf8.count + 32)
)
let parityStreamed = (try? String(contentsOf: parityDst, encoding: .utf8)) ?? ""
let parityExpected = LogRedaction.sanitizeLogForExport(parityInput)
out("STREAM_PARITY", (parityOK && parityStreamed == parityExpected && !parityStreamed.contains("\u{FFFD}")) ? "1" : "0")

// 4b. Ultra-long single line (> maxLineBytes=64) with unbroken secrets & CJK/emoji
let longSk = "sk-" + String(repeating: "A", count: 240)
let longBearer = "Bearer " + String(repeating: "B", count: 240)
let longQuery = "https://api.example.com/v1/data?" + String(repeating: "q", count: 240)
let longAuth = "\"Authorization\":\"Bearer " + String(repeating: "C", count: 240) + "\""
let longEmoji = String(repeating: "你好🚀", count: 40)
let ultraLine = "[10:01:00] 2026-12-16 10:01:00 [Long] \(longEmoji) \(longSk) \(longBearer) \(longQuery) {\(longAuth),\"ok\":1} /Users/secretuser/work\n"
    + "[10:01:01] 2026-12-16 10:01:01 [Body] Body (999999 bytes):\n"
    + String(repeating: "SECRET_BODY_DATA_", count: 500) + "\n"
    + "[10:01:02] 2026-12-16 10:01:02 [Tail] end\n"
let ultraSrc = sdir.appendingPathComponent("ultra.log")
let ultraDst = sdir.appendingPathComponent("ultra.out.log")
try! Data(ultraLine.utf8).write(to: ultraSrc)
let ultraOK = try! LogRedaction.sanitizeLogFile(from: ultraSrc, to: ultraDst, chunkSize: 23, maxLineBytes: 64)
let ultraOut = (try? String(contentsOf: ultraDst, encoding: .utf8)) ?? ""
let ultraClean = ultraOK
    && !ultraOut.contains("\u{FFFD}")
    && ultraOut.contains(longEmoji)
    && !ultraOut.contains(String(repeating: "A", count: 16))
    && !ultraOut.contains(String(repeating: "B", count: 16))
    && !ultraOut.contains(String(repeating: "q", count: 16))
    && !ultraOut.contains(String(repeating: "C", count: 16))
    && !ultraOut.contains("secretuser")
    && !ultraOut.contains("SECRET_BODY_DATA")
    && ultraOut.contains("<request body omitted: 1 lines>")
    && ultraOut.contains("\"ok\":1")
    && ultraOut.contains("[Tail] end")
out("STREAM_ULTRA", ultraClean ? "1" : "0")

// 4c. Cancellation immediately aborts and removes partial files + LogShare-* dir
let cancelParent = sdir.appendingPathComponent("cancel-parent")
try! fm.createDirectory(at: cancelParent, withIntermediateDirectories: true)
let bigCancelSrc = sdir.appendingPathComponent("cancel-src.log")
let cancelBlock = Data((String(repeating: "[10:02:00] 2026-12-16 10:02:00 [Noise] line\n", count: 2000)).utf8)
fm.createFile(atPath: bigCancelSrc.path, contents: nil)
do {
    let h = try FileHandle(forWritingTo: bigCancelSrc)
    for _ in 0..<20 { try h.write(contentsOf: cancelBlock) }
    try h.close()
} catch {
    fatalError("cancel test setup failed: \(error)")
}
var cancelChecks = 0
let cancelledCopies = LogRedaction.sanitizedCopies(of: [bigCancelSrc], in: cancelParent) {
    cancelChecks += 1
    return cancelChecks > 3
}
let remainingAfterCancel = (try? fm.contentsOfDirectory(atPath: cancelParent.path)) ?? ["err"]
out("STREAM_CANCEL", (cancelledCopies.isEmpty && remainingAfterCancel.isEmpty) ? "1" : "0")

// 4d. Stale LogShare-* cleanup preserves unrelated directories
let staleDir = cancelParent.appendingPathComponent("LogShare-stale-test")
let keepDir = cancelParent.appendingPathComponent("KeepMe")
try! fm.createDirectory(at: staleDir, withIntermediateDirectories: true)
try! fm.createDirectory(at: keepDir, withIntermediateDirectories: true)
LogRedaction.cleanupStaleShareDirectories(in: cancelParent, olderThan: 0)
let afterStale = (try? fm.contentsOfDirectory(atPath: cancelParent.path)) ?? []
out("STALE_CLEANUP", (afterStale == ["KeepMe"]) ? "1" : "0")

// 4e. 32 MiB synthetic stress test: bounded memory footprint + full redaction
let stressSrc = sdir.appendingPathComponent("stress-32mb.log")
fm.createFile(atPath: stressSrc.path, contents: nil)
do {
    let h = try FileHandle(forWritingTo: stressSrc)
    let normalLine = "[10:05:00] 2026-12-16 10:05:00 [CellSizing] idx=219 held=122.0 actual=61.3 steady diagnostics payload 0123456789abcdef\n"
    let chunkStr = String(repeating: normalLine, count: 400)
        + "[10:05:01] 2026-12-16 10:05:01 [Auth] Authorization: Bearer \(token) email=ops@example.com\n"
        + "[10:05:02] 2026-12-16 10:05:02 [Body] Body (500 bytes):\n"
        + "  {\"content\":\"SHOULD_BE_DROPPED_STRESS\"}\n"
        + "[10:05:03] 2026-12-16 10:05:03 [After] ok\n"
    let chunkData = Data(chunkStr.utf8)
    var written = 0
    while written < 32 * 1024 * 1024 {
        try h.write(contentsOf: chunkData)
        written += chunkData.count
    }
    try h.close()
} catch {
    fatalError("stress test setup failed: \(error)")
}
let fpBefore = currentFootprintMB()
let stressCopies = LogRedaction.sanitizedCopies(of: [stressSrc], in: sdir)
let fpAfter = currentFootprintMB()
var stressClean = stressCopies.count == 1
if let dst = stressCopies.first {
    let h = try! FileHandle(forReadingFrom: dst)
    var foundOmitted = false
    while let c = try! h.read(upToCount: 512 * 1024), !c.isEmpty {
        let s = String(decoding: c, as: UTF8.self)
        if s.contains("ABCDEFGHIJKLMNOPQRSTUV0123456789") || s.contains("SHOULD_BE_DROPPED_STRESS") || s.contains("ops@example.com") {
            stressClean = false
            break
        }
        if s.contains("<request body omitted: 1 lines>") { foundOmitted = true }
    }
    try? h.close()
    stressClean = stressClean && foundOmitted
}
let fpDelta = (fpBefore >= 0 && fpAfter >= 0) ? (fpAfter - fpBefore) : 0
out("STRESS_32MB", (stressClean && fpDelta <= 24) ? "1" : "0 (clean=\(stressClean), deltaMB=\(fpDelta))")
"""#.write(to: main, atomically: true, encoding: .utf8)

let bin = tmp.appendingPathComponent("redact").path
let (cs, co) = run("/usr/bin/xcrun", ["swiftc", "-o", bin, ios.appendingPathComponent("Shared/LogRedaction.swift").path, main.path])
guard cs == 0 else { print("❌ compile failed:\n\(co)"); exit(1) }
let (_, out) = run(bin, [])
var r: [String: String] = [:]
for line in out.split(separator: "\n") {
    let parts = line.split(separator: "\t", maxSplits: 1)
    if parts.count == 2 { r[String(parts[0])] = String(parts[1]) }
}
let token = "ABCDEFGHIJKLMNOPQRSTUV0123456789"

print("▶️  1. secrets and headers")
check("a secret is its length only", r["SECRET"] == "<redacted len=45>")
check("Authorization carries no token", r["H_AUTH"] == "Authorization: <redacted len=52>")
check("x-goog-api-key / X-Api-Key / Cookie are credentials",
      r["H_GOOG"]?.contains("<redacted len=") == true && r["H_XAPI"] == "X-Api-Key: <redacted len=6>" && r["H_COOKIE"] == "Cookie: <redacted len=5>")
check("ordinary headers pass through", r["H_CT"] == "Content-Type: application/json" && r["H_UA"] == "User-Agent: claude-cli/2.1.280")
print("▶️  2. bodies")
let bigHead = r["BODY_BIG"] ?? ""
check("a large body is its size and a capped head", bigHead.hasPrefix("5063 bytes, head: {\"max_tokens\":128000") && bigHead.hasSuffix("…"))
check("…no more than 160 characters of it", (bigHead.components(separatedBy: "head: ").last ?? "").count <= 161)
check("a small body is shown whole, no ellipsis", r["BODY_SMALL"] == "7 bytes, head: {\"a\":1}")
check("no body", r["BODY_NIL"] == "0 bytes")
let tok = r["BODY_TOKEN"] ?? ""
check("tokens inside the head are scrubbed, on one line", !tok.contains(token) && tok.contains("Bearer ***\"") && !tok.contains("Bearer ******") && tok.contains("sk-***") && !tok.contains("\\n"))
let cjk = r["BODY_CJK"] ?? ""
check("multi-byte text is cut by characters, not mid-byte", cjk.hasPrefix("1200 bytes, head: 你好世界") && !cjk.contains("\u{FFFD}"))
check("scrubTokens covers sk- keys and bearer tokens", r["SCRUB"] == "key sk-*** and Bearer *** end")

print("▶️  3. source guards")
let oauth = source("Providers/Anthropic/OAuthHTTPClient.swift")
check("URLProtocol: no token prefix in 'Set Bearer token'", !oauth.contains("Set Bearer token (prefix:") && oauth.contains("Set Bearer token (len="))
check("URLProtocol: headers go through LogRedaction.headerLine", oauth.contains("LogRedaction.headerLine(key, headers[key] ?? \"\")")
      && !oauth.contains("value.dropFirst(min(7, value.count)).prefix(16)"))
check("URLProtocol: body log is a summary", oauth.contains("[URLProtocol] Body: \\(LogRedaction.bodySummary(capturedBody))")
      && !oauth.contains("formatted.prefix(2000)"))
let anth = source("Providers/Anthropic/AnthropicProvider.swift")
check("Anthropic request log: no 'Full Body' dump", !anth.contains("parts.append(\"  Full Body:\")") && anth.contains("LogRedaction.bodySummary(encodedParameter)"))
let gem = source("Providers/Gemini/GeminiProvider.swift")
check("Gemini request log: headers redacted, body summarised", gem.contains("LogRedaction.headerLine(key, value)") && gem.contains("LogRedaction.bodySummary(body)"))
for (file, needle) in [("Providers/Gemini/GeminiModelsAPI.swift", "oauthToken.prefix(20)"),
                       ("Providers/OpenRouter/OAuth/OpenRouterOAuthManager.swift", "apiKey.prefix(16)"),
                       ("Providers/Anthropic/OAuth/ClaudeOAuthManager.swift", "accessToken.prefix(16)"),
                       ("Providers/OpenAI/OpenAIProvider.swift", "token.prefix(12)")] {
    check("\(file.split(separator: "/").last!): no token prefix logged", !source(file).contains(needle))
}

print("▶️  4. streaming redaction, boundaries, cancellation, and 32 MiB stress")
check("streaming matches sanitizeLogForExport byte-for-byte across tiny UTF-8 chunks", r["STREAM_PARITY"] == "1")
check("ultra-long line carryover redacts split credentials & drops ultra-long body lines without UTF-8 corruption", r["STREAM_ULTRA"] == "1")
check("cancellation aborts streaming and removes temporary LogShare-* directory", r["STREAM_CANCEL"] == "1")
check("cleanupStaleShareDirectories removes stale LogShare-* dirs only", r["STALE_CLEANUP"] == "1")
check("32 MiB synthetic log redacts cleanly with bounded footprint (<= 24 MB delta)", r["STRESS_32MB"] == "1")

print("")
print(failures == 0 ? "✅ ALL PASSED" : "❌ \(failures) FAILURE(S)\n\(out)")
exit(failures == 0 ? 0 : 1)
