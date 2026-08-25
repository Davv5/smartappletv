import Foundation

enum Log {
    static let path = "/tmp/couchremote.log"

    static func line(_ message: String) {
        let text = "\(ISO8601DateFormatter().string(from: Date())) \(message)\n"
        print(message)
        guard let data = text.data(using: .utf8) else { return }
        if FileManager.default.fileExists(atPath: path) {
            if let handle = try? FileHandle(forWritingTo: URL(fileURLWithPath: path)) {
                defer { try? handle.close() }
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: data)
            }
        } else {
            try? data.write(to: URL(fileURLWithPath: path))
        }
    }
}
