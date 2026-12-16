import Foundation
import Observation

enum QuickFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case json = "JSON"
    case sse = "SSE"
    case errors = "Errors"

    var id: String { rawValue }
}

enum SessionColumn: String, CaseIterable, Identifiable, Codable {
    case seq
    case status
    case method
    case endpoint
    case time
    case host
    case proto
    case type
    case size
    case clientIP

    var id: String { rawValue }

    var defaultVisible: Bool {
        switch self {
        case .seq, .status, .method, .endpoint, .time:
            return true
        case .host, .proto, .type, .size, .clientIP:
            return false
        }
    }
}

/// 线程安全的 SSL 免解密域名白名单引擎（供 NIO EventLoop 零阻塞查询）
final class BypassRegistry: @unchecked Sendable {
    static let shared = BypassRegistry()

    private let defaultsKey = "LiteProxy.BypassPatterns.v1"
    static let defaultPatterns = [
        "*.apple.com",
        "*.icloud.com",
        "*.mzstatic.com",
        "gateway.icloud.com",
        "*.push.apple.com",
        "*.googleapis.com"
    ]

    private let lock = NSLock()
    private var patterns: [String]

    private init() {
        let saved = UserDefaults.standard.stringArray(forKey: defaultsKey)
        self.patterns = (saved?.isEmpty == false) ? saved! : Self.defaultPatterns
    }

    func currentPatterns() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return patterns
    }

    func updatePatterns(_ newValue: [String]) {
        lock.lock()
        patterns = newValue
        lock.unlock()
        UserDefaults.standard.set(newValue, forKey: defaultsKey)
    }

    func shouldBypassSSL(host: String) -> Bool {
        let normalized = host.lowercased()
        let snapshot = currentPatterns()

        for pattern in snapshot {
            let p = pattern.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            if p.isEmpty { continue }
            if p.hasPrefix("*.") {
                let suffix = String(p.dropFirst(1))
                let bareDomain = String(p.dropFirst(2))
                if normalized == bareDomain || normalized.hasSuffix(suffix) {
                    return true
                }
            } else if normalized == p {
                return true
            }
        }
        return false
    }
}

@MainActor
@Observable
final class TrafficStore {
    static let shared = TrafficStore()

    private let maxSessions = 1000
    private let columnsDefaultsKey = "LiteProxy.VisibleColumns.v1"
    private let noiseDefaultsKey = "LiteProxy.NoisePatterns.v1"
    private let languageDefaultsKey = "LiteProxy.Language.v1"
    private let focusedHostsDefaultsKey = "LiteProxy.FocusedHosts.v1"
    private let hideTunnelsDefaultsKey = "LiteProxy.HideTunnels.v1"
    private let hideNoiseDefaultsKey = "LiteProxy.HideNoise.v1"
    private let autoScrollDefaultsKey = "LiteProxy.AutoScroll.v1"
    private let searchInBodyDefaultsKey = "LiteProxy.SearchInBody.v1"
    private let categoryFilterDefaultsKey = "LiteProxy.CategoryFilter.v1"
    private let leftCollapsedDefaultsKey = "LiteProxy.IsLeftCollapsed.v1"

    static let defaultNoisePatterns = [
        "/buriedPoints",
        "apilocate.amap.com"
    ]

    var sessions: [TrafficSession] = []
    var selectedSessionID: UUID?
    var isCapturing: Bool = true
    var searchText: String = ""

    var searchInBody: Bool {
        didSet {
            UserDefaults.standard.set(searchInBody, forKey: searchInBodyDefaultsKey)
        }
    }

    var categoryFilter: QuickFilter {
        didSet {
            UserDefaults.standard.set(categoryFilter.rawValue, forKey: categoryFilterDefaultsKey)
        }
    }

    var focusedHosts: Set<String> {
        didSet {
            UserDefaults.standard.set(Array(focusedHosts).sorted(), forKey: focusedHostsDefaultsKey)
        }
    }

    var hideTunnels: Bool {
        didSet {
            UserDefaults.standard.set(hideTunnels, forKey: hideTunnelsDefaultsKey)
        }
    }

    var hideNoise: Bool {
        didSet {
            UserDefaults.standard.set(hideNoise, forKey: hideNoiseDefaultsKey)
        }
    }

    var autoScroll: Bool {
        didSet {
            UserDefaults.standard.set(autoScroll, forKey: autoScrollDefaultsKey)
        }
    }

    var isLeftCollapsed: Bool {
        didSet {
            UserDefaults.standard.set(isLeftCollapsed, forKey: leftCollapsedDefaultsKey)
        }
    }

    var language: AppLanguage {
        didSet {
            UserDefaults.standard.set(language.rawValue, forKey: languageDefaultsKey)
        }
    }

    var strings: AppStrings {
        AppStrings(lang: language)
    }

    var visibleColumns: Set<SessionColumn> {
        didSet {
            let raw = visibleColumns.map(\.rawValue)
            UserDefaults.standard.set(raw, forKey: columnsDefaultsKey)
        }
    }

    var noisePatterns: [String] {
        didSet {
            UserDefaults.standard.set(noisePatterns, forKey: noiseDefaultsKey)
        }
    }

    var bypassPatterns: [String] {
        didSet {
            BypassRegistry.shared.updatePatterns(bypassPatterns)
        }
    }

    private var sequenceCounter: Int = 0

    init() {
        let defaults = UserDefaults.standard
        self.bypassPatterns = BypassRegistry.shared.currentPatterns()

        self.searchInBody = (defaults.object(forKey: searchInBodyDefaultsKey) as? Bool) ?? false

        if let savedCat = defaults.string(forKey: categoryFilterDefaultsKey),
           let parsedCat = QuickFilter(rawValue: savedCat) {
            self.categoryFilter = parsedCat
        } else {
            self.categoryFilter = .all
        }

        if let savedHosts = defaults.stringArray(forKey: focusedHostsDefaultsKey) {
            self.focusedHosts = Set(savedHosts.filter { !$0.isEmpty })
        } else {
            self.focusedHosts = []
        }

        self.hideTunnels = (defaults.object(forKey: hideTunnelsDefaultsKey) as? Bool) ?? true
        self.hideNoise = (defaults.object(forKey: hideNoiseDefaultsKey) as? Bool) ?? true
        self.autoScroll = (defaults.object(forKey: autoScrollDefaultsKey) as? Bool) ?? true
        self.isLeftCollapsed = (defaults.object(forKey: leftCollapsedDefaultsKey) as? Bool) ?? false

        if let savedLang = defaults.string(forKey: languageDefaultsKey),
           let parsed = AppLanguage(rawValue: savedLang) {
            self.language = parsed
        } else {
            self.language = .zh
        }

        if let savedCols = defaults.stringArray(forKey: columnsDefaultsKey), !savedCols.isEmpty {
            var cols = Set(savedCols.compactMap(SessionColumn.init(rawValue:)))
            cols.insert(.endpoint)
            self.visibleColumns = cols
        } else {
            self.visibleColumns = Set(SessionColumn.allCases.filter(\.defaultVisible))
        }

        if let savedNoise = defaults.stringArray(forKey: noiseDefaultsKey) {
            self.noisePatterns = savedNoise
        } else {
            self.noisePatterns = Self.defaultNoisePatterns
        }
    }

    /// 统计活跃业务域名（用于过滤浮层中的域名聚焦）
    var activeHostCounts: [(host: String, count: Int)] {
        var counts: [String: Int] = [:]
        for session in sessions {
            if hideTunnels && session.state == .tunnel { continue }
            if hideNoise && isNoise(session) { continue }
            counts[session.host, default: 0] += 1
        }
        return counts
            .map { (host: $0.key, count: $0.value) }
            .sorted { lhs, rhs in
                if lhs.count != rhs.count { return lhs.count > rhs.count }
                return lhs.host < rhs.host
            }
            .prefix(12)
            .map { $0 }
    }

    var filteredSessions: [TrafficSession] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return sessions.filter { session in
            if hideTunnels && session.state == .tunnel {
                return false
            }
            if hideNoise && isNoise(session) {
                return false
            }
            if !focusedHosts.isEmpty && !focusedHosts.contains(session.host) {
                return false
            }

            switch categoryFilter {
            case .all:
                break
            case .json:
                guard session.contentCategory == .json else { return false }
            case .sse:
                guard session.isSSE || session.contentCategory == .sse else { return false }
            case .errors:
                let isErrCode = (session.statusCode ?? 0) >= 400
                let isFailed: Bool = {
                    if case .failed = session.state { return true }
                    return false
                }()
                guard isErrCode || isFailed else { return false }
            }

            if !query.isEmpty {
                let codeStr = session.statusCode.map(String.init) ?? ""
                let basicMatch = session.host.lowercased().contains(query) ||
                    session.path.lowercased().contains(query) ||
                    session.method.lowercased().contains(query) ||
                    session.fullURL.lowercased().contains(query) ||
                    codeStr.contains(query)
                if !basicMatch {
                    if searchInBody {
                        guard session.matchesBodySearch(query) else { return false }
                    } else {
                        return false
                    }
                }
            }

            return true
        }
    }

    var selectedSession: TrafficSession? {
        guard let id = selectedSessionID else { return nil }
        return sessions.first { $0.id == id }
    }

    // MARK: - 域名聚焦控制（多选）

    func toggleFocusedHost(_ host: String) {
        if focusedHosts.contains(host) {
            focusedHosts.remove(host)
        } else {
            focusedHosts.insert(host)
        }
    }

    func clearFocusedHosts() {
        focusedHosts.removeAll()
    }

    // MARK: - 列显隐控制

    func toggleColumn(_ column: SessionColumn) {
        if column == .endpoint { return }
        if visibleColumns.contains(column) {
            visibleColumns.remove(column)
        } else {
            visibleColumns.insert(column)
        }
    }

    func resetDefaultColumns() {
        visibleColumns = Set(SessionColumn.allCases.filter(\.defaultVisible))
    }

    func showAllColumns() {
        visibleColumns = Set(SessionColumn.allCases)
    }

    // MARK: - 杂音降噪控制

    func isNoise(_ session: TrafficSession) -> Bool {
        guard !noisePatterns.isEmpty else { return false }
        let target = "\(session.host)\(session.path)".lowercased()
        for rule in noisePatterns {
            let trimmed = rule.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !trimmed.isEmpty && target.contains(trimmed) {
                return true
            }
        }
        return false
    }

    func addNoisePattern(_ pattern: String) {
        let trimmed = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !noisePatterns.contains(trimmed) else { return }
        noisePatterns.append(trimmed)
    }

    func removeNoisePattern(_ pattern: String) {
        noisePatterns.removeAll { $0 == pattern }
    }

    func resetDefaultNoisePatterns() {
        noisePatterns = Self.defaultNoisePatterns
    }

    // MARK: - 清空

    func clear() {
        sessions.removeAll()
        selectedSessionID = nil
        sequenceCounter = 0
    }

    // MARK: - SSL Bypass

    func addBypassPattern(_ rawHost: String) {
        let trimmed = rawHost
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .split(separator: ":").first.map(String.init) ?? ""
        guard !trimmed.isEmpty, !bypassPatterns.contains(trimmed) else { return }
        bypassPatterns.append(trimmed)
    }

    func removeBypassPattern(_ pattern: String) {
        bypassPatterns.removeAll { $0 == pattern }
    }

    func resetDefaultBypassPatterns() {
        bypassPatterns = BypassRegistry.defaultPatterns
    }

    func shouldBypassSSL(host: String) -> Bool {
        BypassRegistry.shared.shouldBypassSSL(host: host)
    }

    // MARK: - 会话录制接口

    func recordTunnelSession(clientIP: String, host: String, port: Int) {
        guard isCapturing else { return }
        sequenceCounter += 1
        let target = "\(host):\(port)"
        let session = TrafficSession(
            sequenceNumber: sequenceCounter,
            clientIP: clientIP,
            scheme: "tcp",
            method: "CONNECT",
            host: host,
            path: target,
            fullURL: target,
            isHTTPS: true,
            state: .tunnel,
            contentCategory: .tunnel
        )
        appendSession(session)
    }

    func createSession(
        clientIP: String,
        scheme: String,
        method: String,
        host: String,
        path: String,
        fullURL: String,
        isHTTPS: Bool,
        requestHeaders: [KeyValueItem],
        requestBody: Data
    ) -> TrafficSession? {
        guard isCapturing else { return nil }
        sequenceCounter += 1
        let session = TrafficSession(
            sequenceNumber: sequenceCounter,
            clientIP: clientIP,
            scheme: scheme,
            method: method,
            host: host,
            path: path,
            fullURL: fullURL,
            isHTTPS: isHTTPS,
            requestHeaders: requestHeaders,
            requestBody: requestBody,
            state: .pending,
            contentCategory: .text
        )
        appendSession(session)
        return session
    }

    private func appendSession(_ session: TrafficSession) {
        sessions.append(session)
        if sessions.count > maxSessions {
            let removeCount = sessions.count - maxSessions
            let removedIDs = Set(sessions.prefix(removeCount).map(\.id))
            sessions.removeFirst(removeCount)
            if let selected = selectedSessionID, removedIDs.contains(selected) {
                selectedSessionID = nil
            }
        }
    }
}
