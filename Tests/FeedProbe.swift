import Foundation
import Sparkle

/// Run only in a temporary test bundle. Ask Sparkle for metadata without
/// displaying an alert, downloading an app, or starting an installation.
@main @MainActor final class FeedProbe: NSObject, SPUUpdaterDelegate {
    static let probe = FeedProbe()
    var updater: SPUUpdater!
    var verified = false

    static func main() throws {
        URLCache.shared = URLCache(memoryCapacity: 0, diskCapacity: 0)
        let driver = SPUStandardUserDriver(hostBundle: .main, delegate: nil)
        probe.updater = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: driver, delegate: probe)
        try probe.updater.start()
        probe.updater.checkForUpdateInformation()
        DispatchQueue.main.asyncAfter(deadline: .now() + 25) { print("Feed timeout"); exit(2) }
        RunLoop.main.run()
    }

    func updater(_ updater: SPUUpdater, didFinishLoading appcast: SUAppcast) {
        verified = appcast.signingValidationStatus == .succeeded
    }

    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        guard verified, CommandLine.arguments[1] == "new",
              item.versionString == CommandLine.arguments[2],
              item.fileURL?.absoluteString == CommandLine.arguments[3] else {
            print("Unexpected update", item.versionString)
            exit(1)
        }
        print("PASS older build sees signed update", item.displayVersionString, item.versionString)
        exit(0)
    }

    func updaterDidNotFindUpdate(_ updater: SPUUpdater, error: Error) {
        guard verified, CommandLine.arguments[1] == "current" else { print(error); exit(1) }
        print("PASS no redundant update or downgrade")
        exit(0)
    }

    func updater(_ updater: SPUUpdater, didAbortWithError error: Error) {
        let reason = error as NSError
        if CommandLine.arguments[1] == "invalid" && !verified &&
            reason.domain == SUSparkleErrorDomain && reason.code == SUError.appcastParseError.rawValue {
            print("PASS rejected changed appcast")
            exit(0)
        }
        print(error)
        exit(1)
    }
}
