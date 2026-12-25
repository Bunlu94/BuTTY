import Foundation
import Sparkle
import CryptoKit

@main enum UpdateTests {
    @MainActor static func main() throws {
        testTerminalHistory()
        testSessionEventLog()
        try testSessions()
        let gate = UpdateGate()
        var count = 0
        precondition(!gate.postpone(busy: false) { count += 1 })
        precondition(!gate.waiting)
        precondition(gate.postpone(busy: true) { count += 1 })
        gate.resumeIfIdle(busy: true)
        precondition(gate.waiting && count == 0)
        gate.resumeIfIdle(busy: false)
        gate.resumeIfIdle(busy: false)
        precondition(!gate.waiting && count == 1)
        precondition(gate.postpone(busy: true) { count += 1 })
        gate.cancel()
        gate.resumeIfIdle(busy: false)
        precondition(count == 1)
        print("PASS postpone, finish exactly once, cancel and idle restart")

        // These are optional Objective-C protocol hooks. A typo can compile but never be called.
        for selector in [
            "updater:shouldPostponeRelaunchForUpdate:untilInvokingBlock:",
            "updater:didFinishLoadingAppcast:",
            "updater:shouldProceedWithUpdate:updateCheck:error:",
            "updaterWillRelaunchApplication:",
            "updater:didFinishUpdateCycleForUpdateCheck:error:"
        ] {
            precondition(BuTTYUpdates.instancesRespond(to: NSSelectorFromString(selector)), selector)
        }
        print("PASS Sparkle delegate selectors")
        let plist = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
        let info = try PropertyListSerialization.propertyList(from: plist, format: nil) as! [String:Any]
        precondition(info["SUFeedURL"] as? String == "https://raw.githubusercontent.com/Bunlu94/BuTTY/main/appcast.xml")
        for name in ["SUVerifyUpdateBeforeExtraction","SUEnableAutomaticChecks","SURequireSignedFeed","SURequireFeedBundleIdentifier"] {
            precondition(info[name] as? Bool == true)
        }
        precondition(info["SUAllowsAutomaticUpdates"] as? Bool == false)
        precondition(info["SUSignedFeedFailureExpirationInterval"] as? Int == 0)
        let keyData = Data(base64Encoded: info["SUPublicEDKey"] as! String)!
        _ = try Curve25519.Signing.PublicKey(rawRepresentation: keyData)
        print("PASS HTTPS, valid Ed25519 key, mandatory signed feed and archive, user-approved installation")
    }
}
