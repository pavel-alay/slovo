// The settings file (with the DeepL key) and the learn list.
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
    var deepLKey: String { settings.deepLKey }
    /// Why the settings file cannot be used, shown in Settings.
    @Published private(set) var problem: String?
    @Published private(set) var learnedFronts: Set<String> = []
    var onChange: ((SlovoSettings) -> Void)?

    private let store: JSONFileStore<SlovoSettings>
    let learnURL: URL
    /// Hand edits of config.json and learn.csv apply at once. The folder is watched: saves replace the file.
    private var watcher: FileWatcher?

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
        learnedFronts = LearnCSV.fronts(in: readLearn())
        watcher = FileWatcher(folder: Self.paths.config.deletingLastPathComponent()) { [weak self] in
            MainActor.assumeIsolated { self?.reload() }
        }
    }

    /// Reads the files again; an unreadable config keeps the current settings and says why.
    private func reload() {
        switch store.load() {
        case .loaded(let value), .recovered(let value, _):
            if value != settings { settings = value }
        case .missing:
            break
        case .unreadable(let error):
            problem = error.localizedDescription
        }
        let fronts = LearnCSV.fronts(in: readLearn())
        if fronts != learnedFronts { learnedFronts = fronts }
    }

    func setDeepLKey(_ key: String) {
        settings.deepLKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func save() {
        do {
            try store.save(settings)
            // The file holds the DeepL key: readable by the user only.
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: store.url.path)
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
