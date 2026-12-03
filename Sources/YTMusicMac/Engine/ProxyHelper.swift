import Foundation
import Network
import WebKit

struct ProxyTestResult {
    let success: Bool
    let statusCode: Int?
    let latencyMs: Int
    let message: String
}

enum ProxyHelper {
    @MainActor private static var cachedSession: URLSession?
    @MainActor private static var cachedFingerprint: String = ""

    @MainActor
    static func makeProxyConfigurations(for settings: AppSettings) -> [ProxyConfiguration] {
        switch settings.proxyMode {
        case .system:
            return []
        case .http:
            let host = settings.proxyHost.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !host.isEmpty, let portValue = settings.parsedProxyPort,
                  let port = NWEndpoint.Port(rawValue: portValue) else {
                return []
            }
            let endpoint = NWEndpoint.hostPort(host: NWEndpoint.Host(host), port: port)
            let config = ProxyConfiguration(httpCONNECTProxy: endpoint)
            let user = settings.proxyUsername.trimmingCharacters(in: .whitespacesAndNewlines)
            if !user.isEmpty {
                config.applyCredential(username: user, password: settings.proxyPassword)
            }
            return [config]
        case .socks5:
            let host = settings.proxyHost.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !host.isEmpty, let portValue = settings.parsedProxyPort,
                  let port = NWEndpoint.Port(rawValue: portValue) else {
                return []
            }
            let endpoint = NWEndpoint.hostPort(host: NWEndpoint.Host(host), port: port)
            let config = ProxyConfiguration(socksv5Proxy: endpoint)
            let user = settings.proxyUsername.trimmingCharacters(in: .whitespacesAndNewlines)
            if !user.isEmpty {
                config.applyCredential(username: user, password: settings.proxyPassword)
            }
            return [config]
        }
    }

    @MainActor
    static func applyToWebKit(dataStore: WKWebsiteDataStore, settings: AppSettings) {
        dataStore.proxyConfigurations = makeProxyConfigurations(for: settings)
        // Force URLSession cache invalidation when proxy config changes
        if let existing = cachedSession {
            existing.finishTasksAndInvalidate()
            cachedSession = nil
            cachedFingerprint = ""
        }
    }

    /// Reuses a single URLSession per proxy configuration so artwork/lyrics fetches
    /// never leak sessions or sockets across long listening sessions.
    @MainActor
    static func sharedSession(for settings: AppSettings) -> URLSession {
        let fp = settings.proxyFingerprint
        if let existing = cachedSession, cachedFingerprint == fp {
            return existing
        }
        if let existing = cachedSession {
            existing.finishTasksAndInvalidate()
        }
        let session = buildSession(for: settings, timeout: 12)
        cachedSession = session
        cachedFingerprint = fp
        return session
    }

    @MainActor
    private static func buildSession(for settings: AppSettings, timeout: TimeInterval) -> URLSession {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = timeout
        config.proxyConfigurations = makeProxyConfigurations(for: settings)
        config.httpAdditionalHeaders = [
            "User-Agent": "YTMusicMac/1.1 (https://github.com/local/ytmusic-mac)"
        ]
        return URLSession(configuration: config)
    }

    @MainActor
    static func testYouTubeMusicConnection(settings: AppSettings) async -> ProxyTestResult {
        let session = buildSession(for: settings, timeout: 10)
        defer { session.finishTasksAndInvalidate() }

        guard let url = URL(string: "https://music.youtube.com/generate_204") else {
            return ProxyTestResult(success: false, statusCode: nil, latencyMs: 0, message: "无效的目标地址")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData

        let start = Date()
        do {
            let (_, response) = try await session.data(for: request)
            let elapsed = Int(Date().timeIntervalSince(start) * 1000)
            if let http = response as? HTTPURLResponse {
                let ok = (200...399).contains(http.statusCode)
                let label = ok ? "连接成功 (HTTP \(http.statusCode)，延迟 \(elapsed) ms)" : "返回状态码 HTTP \(http.statusCode) (\(elapsed) ms)"
                return ProxyTestResult(success: ok, statusCode: http.statusCode, latencyMs: elapsed, message: label)
            }
            return ProxyTestResult(success: true, statusCode: nil, latencyMs: elapsed, message: "连接成功 (\(elapsed) ms)")
        } catch {
            let elapsed = Int(Date().timeIntervalSince(start) * 1000)
            return ProxyTestResult(success: false, statusCode: nil, latencyMs: elapsed, message: "连接失败：\(error.localizedDescription)")
        }
    }
}
