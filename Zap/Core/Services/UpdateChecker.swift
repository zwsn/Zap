import AppKit
import Foundation
import Observation
import OSLog

public nonisolated struct GitHubReleaseInfo: Equatable, Sendable {
    public let version: String
    public let tagName: String
    public let htmlURL: URL
    public let releaseNotes: String?
    public let publishedAt: Date?
}

@Observable
public final class UpdateChecker {
    public static let shared = UpdateChecker()

    public static let githubRepo = "zwsn/Zap"
    public static let releasesPageURL = URL(string: "https://github.com/zwsn/Zap/releases")!

    public enum Status: Equatable {
        case idle
        case checking
        case upToDate
        case available(GitHubReleaseInfo)
        case failed(String)
    }

    public private(set) var status: Status = .idle
    public var onStatusChanged: (() -> Void)?

    public var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }

    public var availableRelease: GitHubReleaseInfo? {
        if case .available(let info) = status {
            return info
        }
        return nil
    }

    private let logger = Logger(subsystem: "com.h3r4.zap", category: "UpdateChecker")
    private let lastCheckKey = "zap.updates.lastCheckTimestamp"
    private let checkInterval: TimeInterval = 24 * 60 * 60 // 24 hours
    private let session: URLSession
    private var checkTask: Task<Void, Never>?

    private init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 12
        self.session = URLSession(configuration: config)
    }

    /// Triggers a silent background check if at least 24 hours have passed since the last check.
    public func scheduleBackgroundCheckIfNeeded() {
        let lastCheck = UserDefaults.standard.double(forKey: lastCheckKey)
        if lastCheck > 0, Date().timeIntervalSince1970 - lastCheck < checkInterval {
            return
        }
        Task {
            try? await Task.sleep(for: .seconds(5))
            await checkForUpdates(manual: false)
        }
    }

    public func checkForUpdates(manual: Bool) async {
        checkTask?.cancel()
        let task = Task {
            if manual {
                self.updateStatus(.checking)
            }

            let localVersion = self.currentVersion
            let apiURL = URL(string: "https://api.github.com/repos/\(Self.githubRepo)/releases/latest")!
            var request = URLRequest(url: apiURL)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.setValue("Zap/\(localVersion)", forHTTPHeaderField: "User-Agent")

            do {
                let (data, response) = try await self.session.data(for: request)
                guard !Task.isCancelled else { return }
                guard let http = response as? HTTPURLResponse else {
                    if manual { self.updateStatus(.failed("无效的网络响应")) }
                    return
                }

                if http.statusCode == 404 {
                    UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: self.lastCheckKey)
                    if manual { self.updateStatus(.upToDate) }
                    return
                }

                guard (200..<300).contains(http.statusCode) else {
                    self.logger.warning("GitHub release check returned HTTP \(http.statusCode, privacy: .public)")
                    if manual { self.updateStatus(.failed("检查失败 (HTTP \(http.statusCode))")) }
                    return
                }

                struct Payload: Decodable {
                    let tag_name: String
                    let html_url: String
                    let body: String?
                    let published_at: String?
                }

                let payload = try JSONDecoder().decode(Payload.self, from: data)
                guard let releaseURL = URL(string: payload.html_url) else {
                    if manual { self.updateStatus(.failed("解析发布链接失败")) }
                    return
                }

                UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: self.lastCheckKey)

                let remoteVersion = Self.normalizedVersion(payload.tag_name)
                if Self.isNewerVersion(remoteVersion, than: localVersion) {
                    let isoFormatter = ISO8601DateFormatter()
                    let publishedDate = payload.published_at.flatMap { isoFormatter.date(from: $0) }
                    let info = GitHubReleaseInfo(
                        version: remoteVersion,
                        tagName: payload.tag_name,
                        htmlURL: releaseURL,
                        releaseNotes: payload.body,
                        publishedAt: publishedDate
                    )
                    self.updateStatus(.available(info))
                } else {
                    self.updateStatus(.upToDate)
                }
            } catch {
                guard !Task.isCancelled else { return }
                self.logger.error("Failed to check GitHub updates: \(error.localizedDescription, privacy: .public)")
                if manual {
                    self.updateStatus(.failed("网络连接失败，请稍后重试"))
                }
            }
        }
        checkTask = task
        await task.value
    }

    public func openReleasePage() {
        let targetURL = availableRelease?.htmlURL ?? Self.releasesPageURL
        NSWorkspace.shared.open(targetURL)
    }

    private func updateStatus(_ newStatus: Status) {
        status = newStatus
        onStatusChanged?()
    }

    /// Strips leading `v`/`V` and any pre-release/build suffixes for numeric comparison.
    public nonisolated static func normalizedVersion(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") {
            return String(trimmed.dropFirst())
        }
        return trimmed
    }

    /// Compares dot-separated numeric version components (e.g. `1.10` > `1.9`, `1.4.1` > `1.4`).
    public nonisolated static func isNewerVersion(_ remote: String, than local: String) -> Bool {
        let remoteParts = numericComponents(from: normalizedVersion(remote))
        let localParts = numericComponents(from: normalizedVersion(local))
        let count = max(remoteParts.count, localParts.count)
        guard count > 0 else { return false }

        for i in 0..<count {
            let r = i < remoteParts.count ? remoteParts[i] : 0
            let l = i < localParts.count ? localParts[i] : 0
            if r != l {
                return r > l
            }
        }
        return false
    }

    private nonisolated static func numericComponents(from version: String) -> [Int] {
        // Strip optional pre-release/build metadata like "-beta.1" or "+12"
        let core = version.split(whereSeparator: { $0 == "-" || $0 == "+" }).first ?? Substring(version)
        return core.split(separator: ".").map { Int($0) ?? 0 }
    }
}
