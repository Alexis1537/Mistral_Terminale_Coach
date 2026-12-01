import Foundation
import Observation
#if os(macOS) && canImport(Sparkle)
import Sparkle
#endif

/// Gère les mises à jour automatiques de l'application Mac via Sparkle 2.
/// Sur iOS (ou pendant les tests unitaires), reste un no-op sûr.
@Observable
final class UpdateController {
    var canCheckForUpdates = false
    var automaticallyChecksForUpdates = true
    var statusMessage = ""

    static var appVersionLabel: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "v\(short) (build \(build))"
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
    private var canCheckObservation: NSKeyValueObservation?
    #endif

    init() {
        #if os(macOS) && canImport(Sparkle)
        let isTest = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        guard !isTest else { return }
        let shouldStart = Self.hasPublicEdKey && !Self.feedURLString.isEmpty
        let updaterController = SPUStandardUpdaterController(
            startingUpdater: shouldStart,
            updaterDelegate: nil,
            userDriverDelegate: nil
        )
        self.controller = updaterController
        self.automaticallyChecksForUpdates = updaterController.updater.automaticallyChecksForUpdates
        self.canCheckForUpdates = shouldStart && updaterController.updater.canCheckForUpdates
        if !shouldStart {
            statusMessage = "Clé publique Sparkle (SUPublicEDKey) non configurée sur ce build local."
        }
        self.canCheckObservation = updaterController.updater.observe(\.canCheckForUpdates, options: [.new]) { [weak self] updater, _ in
            DispatchQueue.main.async {
                self?.canCheckForUpdates = shouldStart && updater.canCheckForUpdates
            }
        }
        #endif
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
        #endif
    }
}
