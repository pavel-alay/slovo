// The settings file, the DeepL key in the Keychain and the learn list.
import AppKit
import BobukCore
import BobukSystem
import SlovoCore

@MainActor
final class SettingsStore: ObservableObject {
    static let paths = AppPaths(supportFolder: "Slovo", configFolder: "slovo", overrideVariable: "SLOVO_CONFIG")

    @Published var settings: SlovoSettings {
        didSet {
            guard settings != oldValue else { return }
            save()
            onChange?(oldValue)
        }
    }
    @Published private(set) var deepLKey: String
    /// Why the settings file cannot be used, shown in Settings.
    @Published private(set) var problem: String?
    @Published private(set) var learnedFronts: Set<String> = []
    var onChange: ((SlovoSettings) -> Void)?

    private let store: JSONFileStore<SlovoSettings>
    /// A run with SLOVO_CONFIG must not touch the real key.
    private let keychain = KeychainItem(service: "by.alay.slovo",
                                        account: SettingsStore.paths.isIsolated ? "deepl-check" : "deepl")
    let learnURL: URL

    init() {
        store = JSONFileStore(url: Self.paths.config) { SlovoSettings() }
        learnURL = Self.paths.config.deletingLastPathComponent().appendingPathComponent("learn.csv")
        switch store.load() {
        case .missing(let value), .loaded(let value), .recovered(let value, _):
            settings = value
        case .unreadable(let error):
            settings = SlovoSettings()
            problem = error.localizedDescription
        }
        deepLKey = (try? keychain.read()).flatMap { $0.map { String(decoding: $0, as: UTF8.self) } } ?? ""
        learnedFronts = LearnCSV.fronts(in: readLearn())
    }

    func setDeepLKey(_ key: String) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            if trimmed.isEmpty { try keychain.delete() } else { try keychain.write(Data(trimmed.utf8)) }
            deepLKey = trimmed
        } catch {
            problem = "The key was not saved: \(error.localizedDescription)"
        }
    }

    private func save() {
        do {
            try store.save(settings)
            problem = nil
        } catch {
            problem = error.localizedDescription
        }
    }

    // MARK: Learn list

    /// Adds the entry, or removes it when its front is saved already. True when it is saved now.
    @discardableResult
    func toggleLearned(_ entry: LearnEntry) -> Bool {
        let front = LearnCSV.front(entry, settings.learnFront)
        guard !front.isEmpty else { return false }
        let csv = readLearn()
        let saved = learnedFronts.contains(front)
        let next = saved ? LearnCSV.removing(front: front, from: csv)
                         : LearnCSV.adding(LearnCSV.row(entry, front: settings.learnFront), to: csv)
        do {
            try SafeFile.write(Data(next.utf8), to: learnURL)
            learnedFronts = LearnCSV.fronts(in: next)
        } catch {
            problem = "The learn list was not saved: \(error.localizedDescription)"
        }
        return !saved
    }

    func revealLearnFile() {
        if FileManager.default.fileExists(atPath: learnURL.path) {
            NSWorkspace.shared.activateFileViewerSelecting([learnURL])
        } else {
            NSWorkspace.shared.open(learnURL.deletingLastPathComponent())
        }
    }

    private func readLearn() -> String {
        (try? String(contentsOf: learnURL, encoding: .utf8)) ?? ""
    }
}
