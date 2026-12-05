// The panel content: field, correction line, rows, detail pane and the shortcut footer.
import AppKit
import BobukUI
import SlovoCore
import SwiftUI

struct PanelActions {
    var primary: () -> Void
    var secondary: () -> Void
    var close: () -> Void
    var openSettings: () -> Void
    var scrollDetail: (Int) -> Void
}

struct TranslatorView: View {
    @ObservedObject var model: TranslatorModel
    @ObservedObject var store: SettingsStore
    /// Read in `body`, so a theme change (or macOS turning dark) redraws the panel.
    let theme: ThemeStore
    let focusToken: Int
    let actions: PanelActions

    static let width: CGFloat = 640
    static let wideWidth: CGFloat = 900

    private var palette: PickerPalette { theme.pickerPalette }
    private var ink: Color { Color(nsColor: palette.text) }
    private var muted: Color { Color(nsColor: palette.secondary) }
    private var accent: Color { Color(nsColor: palette.accent) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            InputField(text: $model.text, palette: palette, focusToken: focusToken,
                       onMove: model.move, onScroll: actions.scrollDetail, onReturn: actions.primary,
                       onOptionReturn: { model.translateNow(asTyped: true) },
                       onTab: model.takeCorrection, onCancel: actions.close)
                .frame(height: 30)
                .padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 8)
            Divider()
            if let layoutFix = model.layoutFix {
                suggestionLine(label: model.correction == nil ? "Layout: " : "Layout, corrected: ",
                               segments: model.correction?.segments ?? [Correction.Segment(layoutFix, changed: true)])
            } else if let correction = model.correction {
                suggestionLine(label: "Corrected: ", segments: correction.segments)
            }
            content
            Divider()
            ShortcutFooter(hints, palette: palette, onSettings: actions.openSettings)
                .padding(.horizontal, 14).padding(.vertical, 8)
        }
        .frame(width: model.showsDetail ? Self.wideWidth : Self.width)
        .foregroundStyle(ink)
        .padding(.top, PickerMetrics.accentHeight)
        .background(surface)
        .clipShape(RoundedRectangle(cornerRadius: PickerMetrics.panelRadius))
    }

    /// BobukKit's `pickerPanel` look (surface, accent rule, border) drawn by SwiftUI. Its NSView surface made
    /// macOS start the GPU renderer on the first resize, which loads a ~190 MB shader archive: the footprint
    /// went from 20 to 130 MB on the first translation.
    private var surface: some View {
        let shape = RoundedRectangle(cornerRadius: PickerMetrics.panelRadius)
        return ZStack(alignment: .top) {
            shape.fill(Color(nsColor: palette.surface))
            Rectangle().fill(accent).frame(height: PickerMetrics.accentHeight)
            shape.inset(by: PickerMetrics.borderWidth / 2)
                .stroke(Color(nsColor: palette.border), lineWidth: PickerMetrics.borderWidth)
        }
    }

    @ViewBuilder private var content: some View {
        switch model.problem {
        case .noKey:
            VStack(spacing: 6) {
                Text("Add your DeepL key").font(.system(size: 14, weight: .semibold))
                Text("Slovo needs a DeepL API key to translate.").foregroundStyle(muted)
                Button("Open Settings", action: actions.openSettings)
                    .buttonStyle(QuietButtonStyle(palette: palette, prominent: true, height: 26))
                    .padding(.top, 4)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 22)
        case .other(let message):
            Text(message).foregroundStyle(Color(nsColor: .systemRed))
                .padding(.horizontal, 14).padding(.vertical, 12)
        case nil where !model.rows.isEmpty:
            HStack(alignment: .top, spacing: 10) {
                VStack(spacing: 2) { ForEach(model.rows) { row($0) } }
                if model.showsDetail {
                    Divider()
                    detail.frame(width: 360)
                }
            }
            .padding(.horizontal, 6).padding(.vertical, 6)
        case nil:
            EmptyView()
        }
    }

    private func suggestionLine(label: String, segments: [Correction.Segment]) -> some View {
        var line = AttributedString(label)
        line.foregroundColor = muted
        for segment in segments {
            var piece = AttributedString(segment.text)
            piece.foregroundColor = ink
            if segment.changed { piece.backgroundColor = accent.opacity(0.22) }
            line += piece
        }
        return HStack(spacing: 8) {
            Text(line).font(.system(size: 12)).lineLimit(1)
            Text("⇥ take · ⌥↩ translate as typed").font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundStyle(accent)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14).padding(.top, 8)
    }

    private func row(_ row: TranslatorModel.Row) -> some View {
        PickerRow(selected: row.language == model.selected, palette: palette) {
            HStack(spacing: PickerMetrics.columnSpacing) {
                switch row.state {
                case .failed(let message):
                    Text(message).foregroundStyle(Color(nsColor: .systemRed)).lineLimit(1)
                case .loading where row.text.isEmpty:
                    ProgressView().controlSize(.small)
                default:
                    // Synonyms on the same line, so a row keeps its height.
                    (Text(row.text).font(.system(size: 13))
                        + Text(synonymText(row.language)).font(.system(size: 12)).foregroundColor(muted))
                        .lineLimit(1).truncationMode(.tail)
                        .opacity(row.state == .loading ? 0.45 : 1)
                }
                Spacer(minLength: 0)
                if row.state == .typed {
                    Text("TYPED").font(.system(size: 9, weight: .semibold, design: .monospaced)).foregroundStyle(muted)
                        .padding(.horizontal, 4)
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color(nsColor: palette.border)))
                }
                if isLearned(row) {
                    Text("● learned").font(.system(size: 11, weight: .bold)).foregroundStyle(accent)
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { model.selected = row.language }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(row.language == model.selected ? .isSelected : [])
    }

    private func synonymText(_ language: Language) -> String {
        guard let list = model.synonyms[language], !list.isEmpty else { return "" }
        return "   ≈ " + list.joined(separator: ", ")
    }

    private func isLearned(_ row: TranslatorModel.Row) -> Bool {
        guard store.settings.learnEnabled, let entry = model.learnEntry else { return false }
        let front = LearnCSV.front(entry, store.settings.learnFront)
        let frontLanguage = store.settings.learnFront == .english ? Language.en : entry.source
        return row.language == frontLanguage && store.learnedFronts.contains(front)
    }

    @ViewBuilder private var detail: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                if let entry = model.entry {
                    Text(entry.dictionary.uppercased())
                        .font(.system(size: 9, weight: .semibold, design: .monospaced)).foregroundStyle(muted)
                    Text(entry.headword).font(.system(size: 17, weight: .semibold))
                    if let pronunciation = entry.pronunciation {
                        Text("| \(pronunciation) |").font(.system(size: 14)).foregroundStyle(accent)
                    }
                    Text(entry.body).font(.system(size: 12)).textSelection(.enabled)
                } else if let row = model.selectedRow {
                    Text(row.language.badge).font(.system(size: 9, weight: .semibold, design: .monospaced)).foregroundStyle(muted)
                    Text(row.text).font(.system(size: 13)).textSelection(.enabled)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 4).padding(.vertical, 4)
        }
        // One height for every row and language, so the panel does not jump while you move between rows.
        .frame(height: 280)
    }

    private var hints: [ShortcutHint] {
        let paste = store.settings.returnAction == .paste
        var list: [ShortcutHint] = [.init("↩", paste ? "paste" : "copy"), .init("⌘↩", paste ? "copy" : "paste")]
        // The rows carry no language badge: these say which source ⌘1-⌘3 force.
        list += [.init("⌘1", "EN"), .init("⌘2", "PL"), .init("⌘3", "RU")]
        if model.hasSuggestion { list.append(.init("⇥", model.layoutFix != nil ? "take layout fix" : "take correction")) }
        if store.settings.learnEnabled { list.append(.init("⌘L", "learn")) }
        list.append(.init("⌘D", model.showsDetail ? "hide details" : "details"))
        if model.showsDetail { list.append(.init("⌘↑↓", "scroll details")) }
        if model.entry != nil { list.append(.init("⌘O", "Dictionary")) }
        return list
    }
}
