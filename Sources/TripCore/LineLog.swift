import Foundation

/// A text file with a time on every line: what started, stopped or went wrong while nobody was looking at the phone.
public final class LineLog: @unchecked Sendable {
    private let url: URL, limit: Int
    private let lock = NSLock()

    /// `limit`: bytes. When the file grows past it, the older half goes.
    public init(url: URL, limit: Int = 500_000) { self.url = url; self.limit = limit }

    public func add(_ text: String, at time: Date = Date()) {
        lock.withLock {
            let line = Data("\(time.stamp) \(text)\n".utf8)
            guard let handle = try? FileHandle(forWritingTo: url) else { try? line.write(to: url); return }
            defer { try? handle.close() }
            guard let size = try? handle.seekToEnd() else { return }
            try? handle.write(contentsOf: line)
            if Int(size) + line.count > limit, let all = try? Data(contentsOf: url) {
                let half = all.suffix(limit / 2)
                try? Data(half[(half.firstIndex(of: 0x0A).map { $0 + 1 } ?? half.startIndex)...]).write(to: url, options: .atomic)
            }
        }
    }

    public var text: String { lock.withLock { (try? String(contentsOf: url, encoding: .utf8)) ?? "" } }
    public func clear() { lock.withLock { try? FileManager.default.removeItem(at: url) } }
}
