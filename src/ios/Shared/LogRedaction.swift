import Foundation

/// [T-log-redaction] What may reach a log line from a request: a body is reduced
/// to its size and a short head, a secret to its length.
///
/// The Debug log used to carry pretty-printed request bodies (up to 2,000-3,000
/// characters of chat history, tool output and system prompt per request) and
/// the first 16-20 characters of OAuth access tokens / API keys - one day of
/// logs was 73 MB with token prefixes in it, and those logs get exported and
/// shared. Pretty-printing multi-MB bodies for the log also cost memory on the
/// send path.
enum LogRedaction {
    /// How much of a request body's head a log line keeps.
    static let bodyHeadChars = 160

    /// A secret reduced to its length.
    static func secret(_ value: String) -> String {
        "<redacted len=\(value.count)>"
    }

    /// Header names whose values are credentials.
    static func isSecretHeader(_ name: String) -> Bool {
        let n = name.lowercased()
        if n == "authorization" || n == "proxy-authorization" || n == "cookie" || n == "set-cookie" {
            return true
        }
        return n.contains("api-key") || n.contains("apikey") || n.contains("token")
            || n.contains("secret") || n.contains("session-key")
    }

    /// `name: value`, with a credential's value replaced by its length.
    static func headerLine(_ name: String, _ value: String) -> String {
        "\(name): \(isSecretHeader(name) ? secret(value) : value)"
    }

    /// `N bytes, head: …` - the body's size and its first `bodyHeadChars`
    /// characters on one line, with token-looking strings scrubbed.
    static func bodySummary(_ data: Data?) -> String {
        guard let data, !data.isEmpty else { return "0 bytes" }
        let headBytes = data.prefix(bodyHeadChars * 4)
        var head = String(decoding: headBytes, as: UTF8.self)
        if head.count > bodyHeadChars { head = String(head.prefix(bodyHeadChars)) }
        head = scrubTokens(head)
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
        let more = data.count > headBytes.count || head.count >= bodyHeadChars ? "…" : ""
        return "\(data.count) bytes, head: \(head)\(more)"
    }

    private static let tokenPatterns: [(NSRegularExpression, String)] = {
        // Bearer first: its token may itself be an sk- key, and scrubbing that
        // first would leave "Bearer sk-***" for the second rule to half-eat.
        let specs: [(String, String)] = [
            (#"(?i)\bBearer\s+[A-Za-z0-9._~+/=\-]+"#, "Bearer ***"),
            (#"sk-[A-Za-z0-9_\-]{4,}"#, "sk-***"),
        ]
        return specs.compactMap { spec in
            (try? NSRegularExpression(pattern: spec.0)).map { ($0, spec.1) }
        }
    }()

    /// Replaces API-key / bearer-token looking strings.
    static func scrubTokens(_ text: String) -> String {
        var out = text
        for (regex, template) in tokenPatterns {
            let range = NSRange(out.startIndex..., in: out)
            out = regex.stringByReplacingMatches(in: out, range: range, withTemplate: template)
        }
        return out
    }

    // MARK: - Export sanitising [T-crash-diag-export]

    private static let authPattern = try? NSRegularExpression(
        pattern: #"(?i)("?(?:proxy-)?authorization"?\s*[:=]\s*"?)[^"\n]*"#
    )
    private static let bearerPattern = try? NSRegularExpression(
        pattern: #"(?i)\bBearer\s+[A-Za-z0-9._~+/=\-]+"#
    )
    private static let skPattern = try? NSRegularExpression(
        pattern: #"sk-[A-Za-z0-9_\-]{4,}"#
    )
    private static let urlQueryPattern = try? NSRegularExpression(
        pattern: #"(?i)(https?://[^\s?#"'<>]+)\?[^\s"'<>]*"#
    )
    private static let emailPattern = try? NSRegularExpression(
        pattern: #"[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}"#
    )
    private static let usersPathPattern = try? NSRegularExpression(
        pattern: #"/Users/[^/\s"'<>:]+"#
    )

    private static let needleAuthLower: [UInt8] = Array("authorization".utf8)
    private static let needleBearerLower: [UInt8] = Array("bearer".utf8)
    private static let needleSk: [UInt8] = Array("sk-".utf8)
    private static let needleScheme: [UInt8] = Array("://".utf8)
    private static let needleUsers: [UInt8] = Array("/Users/".utf8)

    private enum StreamCarryover {
        case none
        case untilQuoteOrNewline
        case bearerToken
        case skToken
        case urlQuery
        case emailDomain
        case usersPath
    }

    private static func containsASCIIBytes(_ text: String, needle: [UInt8], caseInsensitive: Bool) -> Bool {
        let nCount = needle.count
        guard nCount > 0 else { return true }
        let utf8 = text.utf8
        if let hit = utf8.withContiguousStorageIfAvailable({ buf -> Bool in
            let count = buf.count
            guard count >= nCount else { return false }
            let limit = count - nCount
            let first = needle[0]
            var i = 0
            while i <= limit {
                var b = buf[i]
                if caseInsensitive, b >= 65 && b <= 90 { b &+= 32 }
                if b == first {
                    var j = 1
                    while j < nCount {
                        var c = buf[i &+ j]
                        if caseInsensitive, c >= 65 && c <= 90 { c &+= 32 }
                        if c != needle[j] { break }
                        j &+= 1
                    }
                    if j == nCount { return true }
                }
                i &+= 1
            }
            return false
        }) {
            return hit
        }
        let bytes = Array(utf8)
        let count = bytes.count
        guard count >= nCount else { return false }
        let limit = count - nCount
        let first = needle[0]
        var i = 0
        while i <= limit {
            var b = bytes[i]
            if caseInsensitive, b >= 65 && b <= 90 { b &+= 32 }
            if b == first {
                var j = 1
                while j < nCount {
                    var c = bytes[i &+ j]
                    if caseInsensitive, c >= 65 && c <= 90 { c &+= 32 }
                    if c != needle[j] { break }
                    j &+= 1
                }
                if j == nCount { return true }
            }
            i &+= 1
        }
        return false
    }

    private static func applyExportSanitization(
        _ text: String,
        home: String,
        trackEndCarryover: Bool
    ) -> (String, StreamCarryover) {
        var out = text
        if home.count > 1, out.contains(home) {
            out = out.replacingOccurrences(of: home, with: "~")
        }

        var carryover: StreamCarryover = .none

        func apply(_ regex: NSRegularExpression?, template: String, ifNeeded: Bool, endCarryover: StreamCarryover) {
            guard ifNeeded, let regex else { return }
            let range = NSRange(out.startIndex..., in: out)
            if trackEndCarryover, carryover == .none {
                if let last = regex.matches(in: out, range: range).last,
                   last.range.location + last.range.length == range.length {
                    carryover = endCarryover
                }
            }
            out = regex.stringByReplacingMatches(in: out, range: range, withTemplate: template)
        }

        apply(authPattern,
              template: "$1<redacted>",
              ifNeeded: containsASCIIBytes(out, needle: needleAuthLower, caseInsensitive: true),
              endCarryover: .untilQuoteOrNewline)
        apply(bearerPattern,
              template: "Bearer ***",
              ifNeeded: containsASCIIBytes(out, needle: needleBearerLower, caseInsensitive: true),
              endCarryover: .bearerToken)
        apply(skPattern,
              template: "sk-***",
              ifNeeded: containsASCIIBytes(out, needle: needleSk, caseInsensitive: false),
              endCarryover: .skToken)
        apply(urlQueryPattern,
              template: "$1?<redacted>",
              ifNeeded: containsASCIIBytes(out, needle: [UInt8(ascii: "?")], caseInsensitive: false)
                  && containsASCIIBytes(out, needle: needleScheme, caseInsensitive: false),
              endCarryover: .urlQuery)
        apply(emailPattern,
              template: "<email>",
              ifNeeded: containsASCIIBytes(out, needle: [UInt8(ascii: "@")], caseInsensitive: false)
                  && containsASCIIBytes(out, needle: [UInt8(ascii: ".")], caseInsensitive: false),
              endCarryover: .emailDomain)
        apply(usersPathPattern,
              template: "/Users/<user>",
              ifNeeded: containsASCIIBytes(out, needle: needleUsers, caseInsensitive: false),
              endCarryover: .usersPath)

        return (out, carryover)
    }

    /// Text leaving the device (crash-diagnostics export, debug.crashDiag.read):
    /// sk- keys, Bearer tokens and Authorization values, URL query parameters
    /// and e-mail addresses are replaced.
    static func sanitizeForExport(_ text: String) -> String {
        applyExportSanitization(text, home: NSHomeDirectory(), trackEndCarryover: false).0
    }

    /// Allocation-free equivalent of `^\[\d\d:\d\d:\d\d\] \d{4}-\d\d-\d\d \d\d:\d\d:\d\d`
    /// over UTF-8 bytes so millions of log lines never bridge to NSString/ICU.
    private static func isLogEntryStartBytes<C: Collection>(_ bytes: C) -> Bool where C.Element == UInt8 {
        var idx = bytes.startIndex
        let end = bytes.endIndex
        @inline(__always) func next() -> UInt8? {
            guard idx < end else { return nil }
            let b = bytes[idx]
            idx = bytes.index(after: idx)
            return b
        }
        @inline(__always) func isDigit(_ b: UInt8?) -> Bool {
            guard let b else { return false }
            return b >= 48 && b <= 57
        }
        // [dd:dd:dd] dddd-dd-dd dd:dd:dd
        guard next() == 91, // [
              isDigit(next()), isDigit(next()), next() == 58, // dd:
              isDigit(next()), isDigit(next()), next() == 58, // dd:
              isDigit(next()), isDigit(next()), next() == 93, // dd]
              next() == 32, // space
              isDigit(next()), isDigit(next()), isDigit(next()), isDigit(next()), next() == 45, // dddd-
              isDigit(next()), isDigit(next()), next() == 45, // dd-
              isDigit(next()), isDigit(next()), next() == 32, // dd<space>
              isDigit(next()), isDigit(next()), next() == 58, // dd:
              isDigit(next()), isDigit(next()), next() == 58, // dd:
              isDigit(next()), isDigit(next()) else {
            return false
        }
        return true
    }

    private static func isRequestBodyStartHeader(_ line: String) -> Bool {
        line.contains("Body (")
            || line.contains("Full Body")
            || line.contains("📤 Anthropic Request")
            || line.contains("Request Body")
    }

    /// A log file prepared for export: every entry that printed a request body
    /// keeps its first line (with the byte count) and loses the body lines
    /// that follow, then sanitizeForExport. Logs written before
    /// [T-log-redaction] carried multi-line pretty-printed bodies (chat history,
    /// tool output, system prompt); this strips them without touching other
    /// multi-line entries.
    static func sanitizeLogForExport(_ log: String) -> String {
        let home = NSHomeDirectory()
        var out: [String] = []
        var dropping = false
        var dropped = 0
        func flush() {
            if dropped > 0 { out.append("  <request body omitted: \(dropped) lines>") }
            dropped = 0
        }
        for line in log.split(separator: "\n", omittingEmptySubsequences: false) {
            let isEntry = isLogEntryStartBytes(line.utf8)
            if isEntry {
                flush()
                let str = String(line)
                dropping = isRequestBodyStartHeader(str)
                out.append(applyExportSanitization(str, home: home, trackEndCarryover: false).0)
            } else if dropping {
                dropped += 1
            } else {
                let str = String(line)
                out.append(applyExportSanitization(str, home: home, trackEndCarryover: false).0)
            }
        }
        flush()
        return out.joined(separator: "\n")
    }

    // MARK: - Streaming bounded-memory file sanitization

    /// Largest prefix length `<= min(bytes.count, limit)` ending on a valid
    /// UTF-8 scalar boundary so multi-byte characters are never split across
    /// streaming segments.
    private static func utf8SafePrefixLength(_ bytes: Data, limit: Int) -> Int {
        let cap = min(bytes.count, limit)
        guard cap > 0 else { return 0 }
        if cap == bytes.count { return cap }
        return bytes.withUnsafeBytes { raw -> Int in
            let buf = raw.bindMemory(to: UInt8.self)
            // Walk back at most 4 bytes to the last UTF-8 lead byte.
            var lead = cap - 1
            let floor = max(0, cap - 4)
            while lead > floor && (buf[lead] & 0xC0) == 0x80 {
                lead -= 1
            }
            let b = buf[lead]
            let seqLen: Int
            if b < 0x80 {
                seqLen = 1
            } else if (b & 0xE0) == 0xC0 {
                seqLen = 2
            } else if (b & 0xF0) == 0xE0 {
                seqLen = 3
            } else if (b & 0xF8) == 0xF0 {
                seqLen = 4
            } else {
                // Invalid lead / stray continuation byte: include up to `cap`.
                return cap
            }
            if lead + seqLen <= cap {
                return lead + seqLen
            }
            if lead > 0 {
                return lead
            }
            // A single scalar starts at 0 and is wider than `limit` (only possible
            // when a test passes tiny `limit < 4`): include the full scalar if present.
            return min(bytes.count, seqLen)
        }
    }

    private static func carryoverConsumeCount(_ bytes: Data, carryover: StreamCarryover) -> Int {
        guard carryover != .none, !bytes.isEmpty else { return 0 }
        return bytes.withUnsafeBytes { raw -> Int in
            let buf = raw.bindMemory(to: UInt8.self)
            var i = 0
            let n = buf.count
            while i < n {
                let b = buf[i]
                let match: Bool
                switch carryover {
                case .none:
                    match = false
                case .untilQuoteOrNewline:
                    match = (b != 34 && b != 10) // not " or \n
                case .bearerToken:
                    match = (b >= 65 && b <= 90) || (b >= 97 && b <= 122) || (b >= 48 && b <= 57)
                        || b == 46 || b == 95 || b == 126 || b == 43 || b == 47 || b == 61 || b == 45
                case .skToken:
                    match = (b >= 65 && b <= 90) || (b >= 97 && b <= 122) || (b >= 48 && b <= 57)
                        || b == 95 || b == 45
                case .urlQuery:
                    match = b != 32 && b != 9 && b != 10 && b != 13 && b != 11 && b != 12
                        && b != 34 && b != 39 && b != 60 && b != 62
                case .emailDomain:
                    match = (b >= 65 && b <= 90) || (b >= 97 && b <= 122) || (b >= 48 && b <= 57)
                        || b == 46 || b == 45
                case .usersPath:
                    match = b != 47 && b != 32 && b != 9 && b != 10 && b != 13 && b != 11 && b != 12
                        && b != 34 && b != 39 && b != 60 && b != 62 && b != 58
                }
                if !match { break }
                i += 1
            }
            return i
        }
    }

    /// True if `bytes[0..<end]` contains an unclosed `authorization[:=]` span
    /// (i.e. no `"` appears after the match before `end`), so splitting earlier
    /// on whitespace must be avoided in favor of letting `.untilQuoteOrNewline`
    /// carry across the segment boundary.
    private static func hasUnclosedAuthorization(_ bytes: Data, upTo end: Int) -> Bool {
        guard end >= needleAuthLower.count else { return false }
        let slice = String(decoding: bytes.prefix(end), as: UTF8.self)
        guard containsASCIIBytes(slice, needle: needleAuthLower, caseInsensitive: true),
              let authPattern else { return false }
        let full = NSRange(slice.startIndex..., in: slice)
        guard let last = authPattern.matches(in: slice, range: full).last else { return false }
        return last.range.location + last.range.length == full.length
    }

    private static func endsWithBearerKeyword(_ bytes: Data, before index: Int) -> Bool {
        var j = index
        return bytes.withUnsafeBytes { raw -> Bool in
            let buf = raw.bindMemory(to: UInt8.self)
            while j > 0 && (buf[j - 1] == 32 || buf[j - 1] == 9) { j -= 1 }
            let len = needleBearerLower.count
            guard j >= len else { return false }
            let start = j - len
            for k in 0..<len {
                var b = buf[start + k]
                if b >= 65 && b <= 90 { b &+= 32 }
                if b != needleBearerLower[k] { return false }
            }
            return true
        }
    }

    /// Picks a safe split offset in `bytes[0..<utf8End]` for an ultra-long line
    /// (> `maxLineBytes`) so multi-byte UTF-8 sequences and credentials are not
    /// sliced in half across segments.
    private static func safeLongLineSplitIndex(_ bytes: Data, utf8End: Int, home: String) -> Int {
        guard utf8End > 1 else { return utf8End }
        if hasUnclosedAuthorization(bytes, upTo: utf8End) {
            return utf8End
        }
        let homeHasSpace = home.contains(" ")
        let searchWindow = min(8192, max(16, utf8End / 2))
        let searchFloor = max(1, utf8End - searchWindow)
        let candidate = bytes.withUnsafeBytes { raw -> Int? in
            let buf = raw.bindMemory(to: UInt8.self)
            var i = utf8End - 1
            while i >= searchFloor {
                let b = buf[i]
                // Delimiters that cannot appear inside URL queries, /Users/,
                // emails, Bearer tokens, or sk- keys: whitespace, ", <, >.
                let isWS = (b == 32 || b == 9)
                let isHardStop = (b == 34 || b == 60 || b == 62)
                if isHardStop || (isWS && !homeHasSpace) {
                    if !(isWS && endsWithBearerKeyword(bytes, before: i)) {
                        return i
                    }
                }
                i -= 1
            }
            return nil
        }
        if let candidate, candidate > 0 {
            return candidate
        }
        // No delimiter found in the tail (e.g. a huge unbroken token or blob).
        // Keep a small UTF-8-safe tail unless that would stall progress, so any
        // credential prefix starting right before `utf8End` stays whole in the
        // next segment; if an unbroken credential already spans into the kept
        // tail, `applyExportSanitization(..., trackEndCarryover: true)` sets
        // `carryover` to redact its remainder cleanly.
        let tailKeep = min(utf8End / 4, max(32, home.utf8.count + 16))
        let target = max(1, utf8End - tailKeep)
        var cut = utf8SafePrefixLength(bytes, limit: target)
        // Avoid splitting an active `http(s)://...` URL before its `?query`
        // delimiter arrives in the next segment.
        let urlBack = bytes.withUnsafeBytes { raw -> Int in
            let buf = raw.bindMemory(to: UInt8.self)
            var p = cut - 1
            while p >= 3 {
                let b = buf[p]
                if b == 63 || b == 32 || b == 9 || b == 34 || b == 39 || b == 60 || b == 62 {
                    break
                }
                if b == 47 && buf[p - 1] == 47 && buf[p - 2] == 58 { // "://"
                    var schemeStart = p - 2
                    while schemeStart > 0 {
                        let ch = buf[schemeStart - 1]
                        let isAlpha = (ch >= 65 && ch <= 90) || (ch >= 97 && ch <= 122)
                        if !isAlpha { break }
                        schemeStart -= 1
                    }
                    if schemeStart > 0 {
                        return schemeStart
                    }
                    break
                }
                p -= 1
            }
            return cut
        }
        cut = urlBack
        // Avoid cutting right inside a short `sk-` prefix (up to 6 bytes before
        // `sk-[...]{4,}` can match).
        if cut > 6 {
            let backed = bytes.withUnsafeBytes { raw -> Int in
                let buf = raw.bindMemory(to: UInt8.self)
                let start = max(0, cut - 6)
                for p in start..<cut {
                    if buf[p] == UInt8(ascii: "s") && p > 0 {
                        return p
                    }
                }
                return cut
            }
            cut = backed
        }
        return max(1, cut)
    }

    /// Streams `sourceURL` to `destinationURL` line-by-line with bounded RAM
    /// (independent of file size) while preserving UTF-8 integrity across chunk
    /// boundaries, ultra-long lines, multi-line request body omission, and all
    /// export credential redaction rules.
    ///
    /// Returns `true` when the sanitized file was atomically written, or
    /// `false` when cancelled (deleting any partial temporary file).
    @discardableResult
    static func sanitizeLogFile(
        from sourceURL: URL,
        to destinationURL: URL,
        chunkSize: Int = 256 * 1024,
        maxLineBytes: Int = 256 * 1024,
        isCancelled: () -> Bool = { false }
    ) throws -> Bool {
        if isCancelled() { return false }

        let fm = FileManager.default
        let effectiveChunk = max(16, chunkSize)
        let effectiveMaxLine = max(16, maxLineBytes)
        let writeFlushThreshold = 64 * 1024
        let home = NSHomeDirectory()

        let reader = try FileHandle(forReadingFrom: sourceURL)
        defer { try? reader.close() }

        let partURL = destinationURL.deletingLastPathComponent()
            .appendingPathComponent(".\(destinationURL.lastPathComponent).\(UUID().uuidString).part")
        guard fm.createFile(atPath: partURL.path, contents: nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        var committed = false
        defer {
            if !committed { try? fm.removeItem(at: partURL) }
        }

        let writer = try FileHandle(forWritingTo: partURL)
        var writerClosed = false
        defer {
            if !writerClosed { try? writer.close() }
        }

        var writeBuffer = Data()
        writeBuffer.reserveCapacity(writeFlushThreshold + 4096)

        func flushWriteBuffer(force: Bool = false) throws {
            guard !writeBuffer.isEmpty, (force || writeBuffer.count >= writeFlushThreshold) else { return }
            try writer.write(contentsOf: writeBuffer)
            writeBuffer.removeAll(keepingCapacity: true)
        }

        func appendUTF8(_ s: String) throws {
            guard !s.isEmpty else { return }
            writeBuffer.append(contentsOf: s.utf8)
            try flushWriteBuffer()
        }

        func appendByte(_ b: UInt8) throws {
            writeBuffer.append(b)
            try flushWriteBuffer()
        }

        var dropping = false
        var droppedCount = 0
        var inLine = false
        var currentLineIsEntry = false
        var entryHeaderProbeTail = ""
        var discardingCurrentLine = false
        var carryover: StreamCarryover = .none
        var pending = Data()
        pending.reserveCapacity(min(effectiveMaxLine + effectiveChunk, 512 * 1024))
        var wroteAnyBytes = false

        func updateEntryDropping(with segment: String) {
            guard currentLineIsEntry && !dropping else { return }
            let probe = entryHeaderProbeTail + segment
            if isRequestBodyStartHeader(probe) {
                dropping = true
                entryHeaderProbeTail = ""
            } else {
                entryHeaderProbeTail = String(probe.suffix(32))
            }
        }

        func flushDroppedSummary(appendNewline: Bool) throws {
            guard droppedCount > 0 else { return }
            let summary = "  <request body omitted: \(droppedCount) lines>"
            droppedCount = 0
            try appendUTF8(summary)
            if appendNewline {
                try appendByte(10)
            }
            wroteAnyBytes = true
        }

        func processCompleteLine(_ bytes: Data, hasNewline: Bool) throws {
            if discardingCurrentLine {
                return
            }
            if !inLine {
                let isEntry = isLogEntryStartBytes(bytes)
                if isEntry {
                    try flushDroppedSummary(appendNewline: true)
                    let str = String(decoding: bytes, as: UTF8.self)
                    dropping = isRequestBodyStartHeader(str)
                    let clean = applyExportSanitization(str, home: home, trackEndCarryover: false).0
                    try appendUTF8(clean)
                    if hasNewline { try appendByte(10) }
                    wroteAnyBytes = true
                } else if dropping {
                    droppedCount += 1
                } else {
                    let str = String(decoding: bytes, as: UTF8.self)
                    let clean = applyExportSanitization(str, home: home, trackEndCarryover: false).0
                    try appendUTF8(clean)
                    if hasNewline { try appendByte(10) }
                    wroteAnyBytes = true
                }
            } else {
                // Tail segment of an already-started kept ultra-long line.
                var slice = bytes
                if carryover != .none {
                    let consumed = carryoverConsumeCount(slice, carryover: carryover)
                    if consumed > 0 {
                        slice = slice.dropFirst(consumed)
                    }
                    carryover = .none
                }
                if !slice.isEmpty {
                    let str = String(decoding: slice, as: UTF8.self)
                    updateEntryDropping(with: str)
                    let clean = applyExportSanitization(str, home: home, trackEndCarryover: false).0
                    try appendUTF8(clean)
                }
                if hasNewline { try appendByte(10) }
                wroteAnyBytes = true
            }
        }

        func flushLongLinePrefix() throws {
            if !inLine {
                let isEntry = isLogEntryStartBytes(pending)
                if isEntry {
                    try flushDroppedSummary(appendNewline: true)
                    currentLineIsEntry = true
                    dropping = false
                    entryHeaderProbeTail = ""
                    inLine = true
                } else if dropping {
                    droppedCount += 1
                    discardingCurrentLine = true
                    inLine = true
                    currentLineIsEntry = false
                    entryHeaderProbeTail = ""
                    pending.removeAll(keepingCapacity: true)
                    return
                } else {
                    currentLineIsEntry = false
                    entryHeaderProbeTail = ""
                    inLine = true
                }
            }

            if carryover != .none {
                let consumed = carryoverConsumeCount(pending, carryover: carryover)
                if consumed > 0 {
                    pending.removeSubrange(0..<consumed)
                }
                if pending.isEmpty {
                    return
                }
                // Encountered a byte outside the carryover pattern.
                carryover = .none
                if pending.count <= effectiveMaxLine {
                    return
                }
            }

            let utf8End = utf8SafePrefixLength(pending, limit: effectiveMaxLine)
            let splitIdx = safeLongLineSplitIndex(pending, utf8End: utf8End, home: home)
            let emitData = pending.prefix(splitIdx)
            let segmentStr = String(decoding: emitData, as: UTF8.self)
            updateEntryDropping(with: segmentStr)
            let (clean, nextCarryover) = applyExportSanitization(
                segmentStr,
                home: home,
                trackEndCarryover: true
            )
            try appendUTF8(clean)
            wroteAnyBytes = true
            pending.removeSubrange(0..<splitIdx)
            carryover = nextCarryover
        }

        var cancelled = false
        var eof = false
        while !eof {
            if isCancelled() {
                cancelled = true
                break
            }
            try autoreleasepool {
                guard let chunk = try reader.read(upToCount: effectiveChunk), !chunk.isEmpty else {
                    eof = true
                    return
                }
                let chunkCount = chunk.count
                var pos = 0
                while pos < chunkCount {
                    if isCancelled() {
                        cancelled = true
                        return
                    }
                    if discardingCurrentLine {
                        if let nl = chunk[pos..<chunkCount].firstIndex(of: 10) {
                            discardingCurrentLine = false
                            inLine = false
                            carryover = .none
                            pos = nl + 1
                        } else {
                            pos = chunkCount
                        }
                        continue
                    }

                    if let nl = chunk[pos..<chunkCount].firstIndex(of: 10) {
                        if pending.isEmpty && !inLine {
                            let lineData = chunk.subdata(in: pos..<nl)
                            try processCompleteLine(lineData, hasNewline: true)
                        } else {
                            if nl > pos {
                                pending.append(chunk[pos..<nl])
                            }
                            try processCompleteLine(pending, hasNewline: true)
                            pending.removeAll(keepingCapacity: true)
                        }
                        inLine = false
                        currentLineIsEntry = false
                        entryHeaderProbeTail = ""
                        discardingCurrentLine = false
                        carryover = .none
                        pos = nl + 1
                    } else {
                        pending.append(chunk[pos..<chunkCount])
                        pos = chunkCount
                        while pending.count > effectiveMaxLine && !discardingCurrentLine {
                            if isCancelled() {
                                cancelled = true
                                return
                            }
                            try flushLongLinePrefix()
                        }
                    }
                }
            }
            if cancelled { break }
        }

        if cancelled {
            return false
        }

        try autoreleasepool {
            if !discardingCurrentLine {
                if !pending.isEmpty || inLine {
                    try processCompleteLine(pending, hasNewline: false)
                    pending.removeAll(keepingCapacity: false)
                } else if dropping {
                    // Preserve `split(omittingEmptySubsequences: false)` EOF behavior
                    // only when there were trailing body lines already dropped;
                    // do not invent an extra line for a clean trailing newline.
                }
            }
            try flushDroppedSummary(appendNewline: false)
            _ = wroteAnyBytes
            try flushWriteBuffer(force: true)
        }

        try writer.close()
        writerClosed = true
        if fm.fileExists(atPath: destinationURL.path) {
            try fm.removeItem(at: destinationURL)
        }
        try fm.moveItem(at: partURL, to: destinationURL)
        committed = true
        return true
    }

    /// Removes stale `LogShare-*` staging directories left behind by previous
    /// share sessions or terminated runs.
    static func cleanupStaleShareDirectories(
        in parent: URL = FileManager.default.temporaryDirectory,
        olderThan age: TimeInterval = 3600
    ) {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(
            at: parent,
            includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey, .creationDateKey],
            options: .skipsHiddenFiles
        ) else { return }
        let cutoff = Date().addingTimeInterval(-max(0, age))
        for url in entries where url.lastPathComponent.hasPrefix("LogShare-") {
            let vals = try? url.resourceValues(forKeys: [.isDirectoryKey, .contentModificationDateKey, .creationDateKey])
            guard vals?.isDirectory == true else { continue }
            let ts = vals?.contentModificationDate ?? vals?.creationDate ?? Date.distantPast
            if age <= 0 || ts < cutoff {
                try? fm.removeItem(at: url)
            }
        }
    }

    // MARK: - Sharing log files [FIX-261106-07]

    /// Copies of the given log files, each streamed through bounded-memory
    /// export redaction, in a fresh temporary folder - what Settings > Logs >
    /// Share hands to the share sheet. Files that cannot be read are left out;
    /// cancelled or empty runs clean up their temporary directory immediately.
    static func sanitizedCopies(
        of urls: [URL],
        in parent: URL = FileManager.default.temporaryDirectory,
        isCancelled: () -> Bool = { false }
    ) -> [URL] {
        guard !urls.isEmpty, !isCancelled() else { return [] }
        let fm = FileManager.default
        let dir = parent.appendingPathComponent("LogShare-\(UUID().uuidString)", isDirectory: true)
        guard (try? fm.createDirectory(at: dir, withIntermediateDirectories: true)) != nil else { return [] }
        var out: [URL] = []
        var cancelled = false
        for url in urls {
            if isCancelled() {
                cancelled = true
                break
            }
            let dest = dir.appendingPathComponent(url.lastPathComponent)
            let ok = autoreleasepool { () -> Bool in
                (try? sanitizeLogFile(from: url, to: dest, isCancelled: isCancelled)) ?? false
            }
            if isCancelled() {
                cancelled = true
                break
            }
            if ok {
                out.append(dest)
            }
        }
        if cancelled || out.isEmpty {
            try? fm.removeItem(at: dir)
            return []
        }
        return out
    }
}
