import Foundation

@objc private protocol SparkleControllerFactory {
    init(startingUpdater: Bool, updaterDelegate: AnyObject?, userDriverDelegate: AnyObject?)
}

@objc private protocol SparkleController {
    var updater: SparkleUpdater { get }
    func checkForUpdates(_ sender: Any?)
}

@objc private protocol SparkleUpdater {
    // Sparkle names this startUpdater:, not the startUpdaterAndReturnError: Swift would derive.
    @objc(startUpdater:) func startUpdater() throws
    var canCheckForUpdates: Bool { get }
}

final class Updater: NSObject {
    private let defaults: UserDefaults
    private var controller: SparkleController?

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    private var currentBuild: String? { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String }

    func takeRecovery() -> Bool {
        let incomplete = defaults.string(forKey: SettingsKey.pendingUpdateBuild.rawValue).map { $0 == currentBuild } ?? false
        defaults.removeObject(forKey: SettingsKey.pendingUpdateBuild.rawValue)
        return incomplete
    }

    func checkForUpdates() -> Bool {
        if controller == nil { controller = startController() }
        guard let controller, controller.updater.canCheckForUpdates else { return false }
        controller.checkForUpdates(nil)
        return true
    }

    private func startController() -> SparkleController? {
        guard let path = Bundle.main.privateFrameworksURL?.appendingPathComponent("Sparkle.framework"),
              (try? Bundle(url: path)?.loadAndReturnError()) != nil,
              let type = NSClassFromString("SPUStandardUpdaterController") else { return nil }
        let factory = unsafeBitCast(type, to: SparkleControllerFactory.Type.self)
        let controller = unsafeBitCast(factory.init(startingUpdater: false, updaterDelegate: self, userDriverDelegate: nil), to: SparkleController.self)
        do {
            try controller.updater.startUpdater()
        } catch {
            NSLog("Nivlet updater failed to start: %@", error.localizedDescription)
            return nil
        }
        return controller
    }

    @objc func updaterWillRelaunchApplication(_ updater: AnyObject) {
        defaults.set(currentBuild, forKey: SettingsKey.pendingUpdateBuild.rawValue)
    }

    @objc func updater(_ updater: AnyObject, didAbortWithError error: Error) {
        defaults.removeObject(forKey: SettingsKey.pendingUpdateBuild.rawValue)
    }
}
