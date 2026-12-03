import Foundation
import Observation
import UserNotifications
#if os(macOS)
import AppKit
#endif
#if os(macOS) && canImport(Sparkle)
import Sparkle
#endif

/// Résultat d'analyse d'un flux Sparkle `appcast.xml` (testable sans réseau).
struct AppcastRelease: Equatable {
    let build: String
    let shortVersion: String
}

/// Gère les mises à jour automatiques de l'application Mac via Sparkle 2,
/// avec détection proactive, pastille rouge (app + Dock) et notification macOS (issue #51).
/// Sur iOS (ou pendant les tests unitaires), reste un no-op sûr.
@Observable
final class UpdateController {
    var canCheckForUpdates = false
    var automaticallyChecksForUpdates = true
    var statusMessage = ""
    /// Version plus récente détectée dans l'appcast ou par Sparkle (ex. `"1.0.3"`).
    var availableUpdateVersion: String?
    var availableUpdateBuild: String?

    var hasAvailableUpdate: Bool {
        availableUpdateVersion != nil
    }

    private static let lastNotifiedBuildKey = "coachHLP.lastNotifiedUpdateBuild"
    private static let notificationIDPrefix = "coachHLP.update."
    private var periodicCheckTask: Task<Void, Never>?

    static var currentShortVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }

    static var currentBuildNumber: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
    }

    static var appVersionLabel: String {
        "v\(currentShortVersion) (build \(currentBuildNumber))"
    }

    static var feedURLString: String {
        Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String ?? ""
    }

    static var hasPublicEdKey: Bool {
        let key = (Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return !key.isEmpty
    }

    #if os(macOS) && canImport(Sparkle)
    private var controller: SPUStandardUpdaterController?
    private var sparkleDelegate: SparkleUpdateDelegateProxy?
    private var canCheckObservation: NSKeyValueObservation?
    #endif

    init() {
        #if os(macOS) && canImport(Sparkle)
        let isTest = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        guard !isTest else { return }
        let shouldStart = Self.hasPublicEdKey && !Self.feedURLString.isEmpty
        let delegateProxy = SparkleUpdateDelegateProxy()
        self.sparkleDelegate = delegateProxy
        let updaterController = SPUStandardUpdaterController(
            startingUpdater: shouldStart,
            updaterDelegate: delegateProxy,
            userDriverDelegate: nil
        )
        self.controller = updaterController
        self.automaticallyChecksForUpdates = updaterController.updater.automaticallyChecksForUpdates
        self.canCheckForUpdates = shouldStart && updaterController.updater.canCheckForUpdates

        delegateProxy.onValidUpdate = { [weak self] shortVersion, build in
            DispatchQueue.main.async {
                self?.markUpdateAvailable(shortVersion: shortVersion, build: build)
            }
        }
        delegateProxy.onNoUpdate = { [weak self] in
            DispatchQueue.main.async {
                self?.clearAvailableUpdate()
            }
        }

        if !shouldStart {
            statusMessage = "Clé publique Sparkle (SUPublicEDKey) non configurée sur ce build local."
        }
        self.canCheckObservation = updaterController.updater.observe(\.canCheckForUpdates, options: [.new]) { [weak self] updater, _ in
            DispatchQueue.main.async {
                self?.canCheckForUpdates = shouldStart && updater.canCheckForUpdates
            }
        }
        if shouldStart {
            startProactiveAppcastPolling()
        }
        #endif
    }

    deinit {
        periodicCheckTask?.cancel()
    }

    func checkForUpdates() {
        #if os(macOS) && canImport(Sparkle)
        guard Self.hasPublicEdKey else {
            statusMessage = "Configure SUPublicEDKey via scripts/release_macos.sh pour activer les mises à jour signées."
            return
        }
        statusMessage = ""
        controller?.checkForUpdates(nil)
        #endif
    }

    func setAutomaticallyChecks(_ enabled: Bool) {
        automaticallyChecksForUpdates = enabled
        #if os(macOS) && canImport(Sparkle)
        controller?.updater.automaticallyChecksForUpdates = enabled
        if enabled {
            startProactiveAppcastPolling()
        } else {
            periodicCheckTask?.cancel()
            periodicCheckTask = nil
        }
        #endif
    }

    /// Vérifie proactivement l'appcast au démarrage puis toutes les 30 minutes
    /// pour afficher immédiatement la pastille rouge et envoyer une notification macOS.
    private func startProactiveAppcastPolling() {
        periodicCheckTask?.cancel()
        periodicCheckTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            while !Task.isCancelled {
                guard let self else { return }
                if self.automaticallyChecksForUpdates {
                    await self.refreshAvailableUpdateFromAppcast()
                }
                try? await Task.sleep(nanoseconds: 30 * 60 * 1_000_000_000)
            }
        }
    }

    @MainActor
    func refreshAvailableUpdateFromAppcast(session: URLSession = .shared) async {
        guard let url = URL(string: Self.feedURLString), !Self.feedURLString.isEmpty else { return }
        var req = URLRequest(url: url)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.timeoutInterval = 15
        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse,
              http.statusCode == 200,
              let xml = String(data: data, encoding: .utf8),
              let latest = Self.parseLatestAppcastRelease(xml: xml) else {
            return
        }
        if Self.isRemoteNewer(remoteBuild: latest.build, currentBuild: Self.currentBuildNumber) {
            markUpdateAvailable(shortVersion: latest.shortVersion, build: latest.build)
        } else {
            clearAvailableUpdate()
        }
    }

    @MainActor
    func markUpdateAvailable(shortVersion: String, build: String, defaults: UserDefaults = .standard) {
        let cleanShort = shortVersion.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanBuild = build.trimmingCharacters(in: .whitespacesAndNewlines)
        availableUpdateVersion = cleanShort.isEmpty ? cleanBuild : cleanShort
        availableUpdateBuild = cleanBuild.isEmpty ? cleanShort : cleanBuild
        #if os(macOS)
        NSApp.dockTile.badgeLabel = "1"
        #endif

        let dedupKey = availableUpdateBuild ?? availableUpdateVersion ?? ""
        guard !dedupKey.isEmpty, defaults.string(forKey: Self.lastNotifiedBuildKey) != dedupKey else {
            return
        }
        defaults.set(dedupKey, forKey: Self.lastNotifiedBuildKey)
        postSystemUpdateNotification(versionLabel: availableUpdateVersion ?? dedupKey, build: dedupKey)
    }

    @MainActor
    func clearAvailableUpdate() {
        availableUpdateVersion = nil
        availableUpdateBuild = nil
        #if os(macOS)
        NSApp.dockTile.badgeLabel = nil
        #endif
    }

    private func postSystemUpdateNotification(versionLabel: String, build: String) {
        let isTest = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        guard !isTest else { return }
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = "Mise à jour Coach HLP disponible"
            content.body = "La version v\(versionLabel) est prête. Ouvre Coach HLP et clique sur « Mise à jour » pour l'installer."
            content.sound = .default
            let request = UNNotificationRequest(
                identifier: Self.notificationIDPrefix + build,
                content: content,
                trigger: nil
            )
            center.add(request)
        }
    }

    // MARK: - Parsing appcast & comparaison de versions (pur & testable)

    static func parseLatestAppcastRelease(xml: String) -> AppcastRelease? {
        let itemPattern = #"<item\b[\s\S]*?</item>"#
        guard let itemRegex = try? NSRegularExpression(pattern: itemPattern, options: [.caseInsensitive]) else {
            return nil
        }
        let nsXML = xml as NSString
        let matches = itemRegex.matches(in: xml, range: NSRange(location: 0, length: nsXML.length))
        var releases: [AppcastRelease] = []
        for match in matches {
            let block = nsXML.substring(with: match.range)
            let build = extractTag("sparkle:version", in: block)
                ?? extractAttribute("sparkle:version", in: block)
            let short = extractTag("sparkle:shortVersionString", in: block)
                ?? extractAttribute("sparkle:shortVersionString", in: block)
                ?? build
            if let build, !build.isEmpty, let short, !short.isEmpty {
                releases.append(AppcastRelease(build: build, shortVersion: short))
            }
        }
        return releases.max { a, b in
            !isRemoteNewer(remoteBuild: a.build, currentBuild: b.build) && a.build != b.build
        }
    }

    static func isRemoteNewer(remoteBuild: String, currentBuild: String) -> Bool {
        let rParts = remoteBuild.split(separator: ".").map { Int($0) ?? 0 }
        let cParts = currentBuild.split(separator: ".").map { Int($0) ?? 0 }
        let count = max(rParts.count, cParts.count)
        guard count > 0 else { return false }
        for i in 0..<count {
            let r = i < rParts.count ? rParts[i] : 0
            let c = i < cParts.count ? cParts[i] : 0
            if r != c { return r > c }
        }
        return false
    }

    private static func extractTag(_ tag: String, in text: String) -> String? {
        let escaped = NSRegularExpression.escapedPattern(for: tag)
        let pattern = "<\(escaped)>([^<]+)</\(escaped)>"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let m = regex.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)),
              m.numberOfRanges >= 2 else { return nil }
        return (text as NSString).substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func extractAttribute(_ attr: String, in text: String) -> String? {
        let escaped = NSRegularExpression.escapedPattern(for: attr)
        let pattern = "\(escaped)=\"([^\"]+)\""
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let m = regex.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)),
              m.numberOfRanges >= 2 else { return nil }
        return (text as NSString).substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

#if os(macOS) && canImport(Sparkle)
private final class SparkleUpdateDelegateProxy: NSObject, SPUUpdaterDelegate {
    var onValidUpdate: ((String, String) -> Void)?
    var onNoUpdate: (() -> Void)?

    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        let short = item.displayVersionString
        let build = item.versionString
        onValidUpdate?(short, build)
    }

    func updaterDidNotFindUpdate(_ updater: SPUUpdater) {
        onNoUpdate?()
    }
}
#endif
