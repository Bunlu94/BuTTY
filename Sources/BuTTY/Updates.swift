import AppKit
import Combine
import Sparkle

extension Workspace {
    var runningSessions: Int {
        tabs.filter { $0.started && !$0.ended }.count
    }
}

/// Re-check right before resuming. A new connection can open between tab closure
/// and the next main queue turn. The callback belongs to one update cycle only.
@MainActor final class UpdateGate {
    private var pending: (() -> Void)?
    var waiting: Bool { pending != nil }

    func postpone(busy: Bool, install: @escaping () -> Void) -> Bool {
        guard busy else { return false }
        pending = install
        return true
    }

    func resumeIfIdle(busy: Bool) {
        guard !busy, let resume = pending else { return }
        pending = nil
        resume()
    }

    func cancel() { pending = nil }
}

@MainActor final class BuTTYUpdates: NSObject, ObservableObject, SPUUpdaterDelegate {
    private let workspace: Workspace
    private let gate = UpdateGate()
    private var observations = Set<AnyCancellable>()
    private var verifiedFeed = false
    private lazy var controller = SPUStandardUpdaterController(
        startingUpdater: false, updaterDelegate: self, userDriverDelegate: nil)
    @Published private(set) var canCheck = false
    @Published private(set) var automatic = false
    @Published private(set) var waiting = false
    private(set) var relaunching = false

    init(workspace: Workspace) {
        self.workspace = workspace
        super.init()
    }

    func start() {
        controller.startUpdater()
        let updater = controller.updater
        updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheck)
        updater.publisher(for: \.automaticallyChecksForUpdates).assign(to: &$automatic)
        // Include hidden tabs and transfers, even if an ended tab remains open.
        workspace.$tabs.map { tabs in
            Publishers.MergeMany(tabs.map { $0.$ended })
                .map { _ in () }.prepend(()).eraseToAnyPublisher()
        }
        .switchToLatest()
        .receive(on: DispatchQueue.main)
        .sink { [weak self] in
            guard let self, self.gate.waiting else { return }
            self.gate.resumeIfIdle(busy: self.workspace.runningSessions > 0)
            self.waiting = self.gate.waiting
        }.store(in: &observations)
    }

    func setAutomatic(_ enabled: Bool) {
        controller.updater.automaticallyChecksForUpdates = enabled
    }

    func check() { controller.checkForUpdates(nil) }

    func updater(_ updater: SPUUpdater, didFinishLoading appcast: SUAppcast) {
        verifiedFeed = appcast.signingValidationStatus == .succeeded
    }

    func updater(_ updater: SPUUpdater, shouldProceedWithUpdate item: SUAppcastItem,
                 updateCheck: SPUUpdateCheck) throws {
        // Reject even a restricted fallback item from a feed with a bad signature.
        guard verifiedFeed, item.fileURL?.scheme == "https", item.fileURL?.host == "github.com",
              item.fileURL?.path.hasPrefix("/Bunlu94/BuTTY/releases/download/") == true else {
            throw NSError(domain: "app.butty.mac.updates", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "BuTTY güncellemesinin kaynağı veya imzası doğrulanamadı."
            ])
        }
    }

    func updater(_ updater: SPUUpdater, shouldPostponeRelaunchForUpdate item: SUAppcastItem,
                 untilInvokingBlock install: @escaping () -> Void) -> Bool {
        waiting = gate.postpone(busy: workspace.runningSessions > 0, install: install)
        if waiting {
            workspace.message = "Güncelleme hazır. Açık oturumlar ve dosya aktarımları bitince BuTTY yeniden başlayacak."
        }
        return waiting
    }

    func updaterWillRelaunchApplication(_ updater: SPUUpdater) {
        relaunching = true
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: Error?) {
        verifiedFeed = false
        relaunching = false
        gate.cancel()
        waiting = false
    }
}
