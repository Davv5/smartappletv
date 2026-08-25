import Foundation

public enum MediaAction: String, Equatable, Sendable {
    case playPause
    case volumeUp
    case volumeDown
    case mute
}

public enum Intent: Equatable, Sendable {
    case openURL(URL)
    case openApp(String)
    case keystroke(keys: String, times: Int)
    case media(MediaAction)
    case type(String)
    case scroll(dx: Int, dy: Int)
    case leftClick
    case unsupported(String)
}

public struct CommandInterpreter: Sendable {
    public init() {}

    public func interpret(_ raw: String) -> Intent {
        let text = Self.normalize(raw)
        guard !text.isEmpty else { return .type("") }

        if let intent = matchOpen(text) { return intent }
        if let intent = matchSearch(text) { return intent }
        if let intent = matchKeystroke(text) { return intent }
        if let intent = matchMedia(text) { return intent }
        if let intent = matchNav(text) { return intent }
        if text == "click" || text.hasPrefix("click the") || text.hasPrefix("click on") {
            if text.contains("pink") || text.contains("elephant") || text.contains("home icon") {
                return .unsupported(raw)
            }
            return .leftClick
        }
        if text.hasPrefix("scroll down") { return .scroll(dx: 0, dy: -8) }
        if text.hasPrefix("scroll up") { return .scroll(dx: 0, dy: 8) }
        if text.hasPrefix("type ") {
            return .type(String(raw.trimmingCharacters(in: .whitespacesAndNewlines).dropFirst(5)))
        }
        if Self.looksLikeCommand(text) {
            return .unsupported(raw)
        }
        return .type(raw.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    static func normalize(_ raw: String) -> String {
        raw.lowercased()
            .replacingOccurrences(of: "[.,!?]", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
    }

    private func matchOpen(_ text: String) -> Intent? {
        let apps: [(String, String)] = [
            ("terminal", "Terminal"),
            ("system settings", "System Settings"),
            ("system preferences", "System Settings"),
            ("chrome", "Google Chrome"),
            ("safari", "Safari"),
            ("spotify", "Spotify")
        ]
        for (needle, app) in apps {
            if text == "open \(needle)" || text == "open the \(needle)" {
                return .openApp(app)
            }
        }

        if text.contains("youtube") && (text.hasPrefix("open") || text.hasPrefix("go to") || text.contains("new tab")) {
            return .openURL(URL(string: "https://www.youtube.com")!)
        }
        if text.contains("netflix") && (text.hasPrefix("open") || text.hasPrefix("go to")) {
            return .openURL(URL(string: "https://www.netflix.com")!)
        }
        if text.hasPrefix("go to ") {
            var host = String(text.dropFirst(6)).replacingOccurrences(of: " ", with: "")
            if host.hasSuffix("in a new tab") {
                host = host.replacingOccurrences(of: "inanewtab", with: "")
            }
            if host.contains(".") || host == "youtube" {
                if !host.contains(".") { host = "www.\(host).com" }
                if !host.hasPrefix("http") { host = "https://\(host)" }
                if let url = URL(string: host) { return .openURL(url) }
            }
        }
        if text.hasPrefix("open ") {
            let rest = String(text.dropFirst(5))
            if rest.contains(".") {
                var host = rest.replacingOccurrences(of: " ", with: "")
                if !host.hasPrefix("http") { host = "https://\(host)" }
                if let url = URL(string: host) { return .openURL(url) }
            }
        }
        return nil
    }

    private func matchSearch(_ text: String) -> Intent? {
        if let q = Self.after(text, prefixes: ["search for ", "search "]) {
            if q.hasSuffix(" on youtube") {
                let term = String(q.dropLast(" on youtube".count))
                return .openURL(Self.youtubeSearch(term))
            }
            if q.hasSuffix(" on spotify") {
                let term = String(q.dropLast(" on spotify".count))
                return .openURL(Self.spotifySearch(term))
            }
            return .openURL(Self.googleSearch(q))
        }
        return nil
    }

    private func matchKeystroke(_ text: String) -> Intent? {
        if text == "new tab" || text == "open a new tab" || text == "open a new tab in chrome" {
            return .keystroke(keys: "cmd+t", times: 1)
        }
        if text == "close tab" { return .keystroke(keys: "cmd+w", times: 1) }
        if text.hasPrefix("switch to the ") && text.contains(" tab") {
            let n = Self.ordinal(in: text)
            if n >= 1 && n <= 9 { return .keystroke(keys: "cmd+\(n)", times: 1) }
        }
        if let parsed = Self.parsePress(text) { return parsed }
        if text == "fullscreen" || text == "full screen" || text == "go fullscreen" {
            return .keystroke(keys: "ctrl+cmd+f", times: 1)
        }
        if text == "escape" || text == "press escape" || text == "go back" {
            return .keystroke(keys: "escape", times: 1)
        }
        return nil
    }

    private func matchMedia(_ text: String) -> Intent? {
        switch text {
        case "play", "pause", "play pause", "play/pause": return .media(.playPause)
        case "volume up", "turn it up": return .media(.volumeUp)
        case "volume down", "turn it down": return .media(.volumeDown)
        case "mute", "unmute": return .media(.mute)
        default: return nil
        }
    }

    private func matchNav(_ text: String) -> Intent? {
        if text.hasPrefix("cd into ") || text.hasPrefix("cd ") {
            return .unsupported(text)
        }
        if text == "list files" { return .unsupported(text) }
        return nil
    }

    static func looksLikeCommand(_ text: String) -> Bool {
        let verbs = ["open", "go", "click", "press", "search", "switch", "scroll", "type", "play", "pause"]
        return verbs.contains { text == $0 || text.hasPrefix($0 + " ") }
    }

    static func after(_ text: String, prefixes: [String]) -> String? {
        for p in prefixes where text.hasPrefix(p) {
            let rest = String(text.dropFirst(p.count)).trimmingCharacters(in: .whitespaces)
            if !rest.isEmpty { return rest }
        }
        return nil
    }

    static func ordinal(in text: String) -> Int {
        let map = ["first": 1, "second": 2, "third": 3, "fourth": 4, "fifth": 5, "sixth": 6, "seventh": 7, "eighth": 8, "ninth": 9]
        for (word, n) in map where text.contains(word) { return n }
        return 0
    }

    static func parsePress(_ text: String) -> Intent? {
        guard text.hasPrefix("press ") else { return nil }
        var rest = String(text.dropFirst(6))
        var times = 1
        if let range = rest.range(of: #"\s+(\d+)\s*times?$"#, options: .regularExpression) {
            let num = rest[range].trimmingCharacters(in: .whitespaces).prefix { $0.isNumber }
            times = Int(num) ?? 1
            rest.removeSubrange(range)
        }
        let keys = rest.replacingOccurrences(of: " ", with: "").lowercased()
        guard !keys.isEmpty else { return nil }
        return .keystroke(keys: keys, times: max(times, 1))
    }

    static func googleSearch(_ q: String) -> URL {
        var c = URLComponents(string: "https://www.google.com/search")!
        c.queryItems = [URLQueryItem(name: "q", value: q)]
        return c.url!
    }

    static func youtubeSearch(_ q: String) -> URL {
        var c = URLComponents(string: "https://www.youtube.com/results")!
        c.queryItems = [URLQueryItem(name: "search_query", value: q)]
        return c.url!
    }

    static func spotifySearch(_ q: String) -> URL {
        let encoded = q.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? q
        return URL(string: "https://open.spotify.com/search/\(encoded)")!
    }
}
