//
//  PromptView.swift
//  Browserino
//
//  Created by Aleksandr Strizhnev on 06.06.2024.
//

import AppKit
import SwiftUI

/// One row of the picker: an app that handles the link's host, a browser,
/// or one of a browser's containers or profiles.
enum PromptEntry: Identifiable, Equatable {
    case app(App)
    case browser(URL)
    case variant(URL, BrowserVariant)

    var id: String {
        switch self {
        case .app(let app):
            return "app:\(app.host):\(app.app.path)"
        case .browser(let browser):
            return "browser:\(browser.path)"
        case .variant(let browser, let variant):
            return Self.variantPrefix(for: browser) + variant.id
        }
    }

    static func variantPrefix(for browser: URL) -> String {
        "variant:\(browser.path)\u{1F}"
    }

    var appURL: URL {
        switch self {
        case .app(let app):
            return app.app
        case .browser(let browser), .variant(let browser, _):
            return browser
        }
    }
}

/// Links waiting for a choice. Links that arrive while the picker is open
/// join the queue instead of replacing the one shown. Checked links are
/// opened together by the next choice.
final class LinkQueue: ObservableObject {
    struct Item: Identifiable, Equatable {
        let id = UUID()
        /// One open request; usually one link, several when several links
        /// were opened at once.
        let urls: [URL]
        /// The app the link came from, when macOS says.
        let source: String?
        var checked: Bool
    }

    @Published private(set) var items: [Item] = []

    /// The link shown in the header: the oldest.
    var current: Item? { items.first }

    var checkedItems: [Item] { items.filter(\.checked) }

    func add(_ urls: [URL], source: String?) {
        // The first link starts checked, so ↵ opens it as before.
        items.append(Item(urls: urls, source: source, checked: items.isEmpty))
    }

    func toggle(_ id: Item.ID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else {
            return
        }
        items[index].checked.toggle()
    }

    func checkAll() {
        for index in items.indices {
            items[index].checked = true
        }
    }

    func remove(_ removed: [Item]) {
        let ids = Set(removed.map(\.id))
        items.removeAll { ids.contains($0.id) }
        ensureCurrentChecked()
    }

    func skipCurrent() {
        guard !items.isEmpty else {
            return
        }
        items.removeFirst()
        ensureCurrentChecked()
    }

    func removeAll() {
        items.removeAll()
    }

    /// After links are opened or skipped, the next one shown starts checked,
    /// unless some are still checked from before.
    private func ensureCurrentChecked() {
        if !items.isEmpty && !items.contains(where: \.checked) {
            items[0].checked = true
        }
    }
}

struct PromptView: View {
    @AppStorage("browsers") private var browsers: [URL] = []
    @AppStorage("hiddenBrowsers") private var hiddenBrowsers: [URL] = []
    @AppStorage("apps") private var apps: [App] = []
    @AppStorage("shortcuts") private var shortcuts: [String: String] = [:]
    @AppStorage("rules") private var rules: [Rule] = []

    @AppStorage("copy_closeAfterCopy") private var closeAfterCopy: Bool = false
    @AppStorage("copy_alternativeShortcut") private var alternativeShortcut: Bool = false
    @AppStorage("apps_atTop") private var appsAtTop: Bool = true

    @ObservedObject var queue: LinkQueue
    /// Closes the picker.
    var dismiss: () -> Void
    /// Called with the height that shows every row without scrolling.
    var fitHeight: (CGFloat) -> Void

    @State private var opacityAnimation = 0.0
    @State private var selectedID: String?
    @State private var alwaysUseChoice = false
    @State private var variants: [String: [BrowserVariant]] = [:]
    @FocusState private var focused: Bool

    @State private var pickerHeight: CGFloat = 0
    @State private var listHeight: CGFloat = 0
    @State private var rowsHeight: CGFloat = 0
    @State private var queueRowsHeight: CGFloat = 0

    private static let maximumQueueHeight: CGFloat = 110

    /// The picker's height if its list were exactly as tall as its rows.
    private var fittedHeight: CGFloat {
        pickerHeight - listHeight + rowsHeight
    }

    /// The links of the request shown in the header.
    var urls: [URL] {
        queue.current?.urls ?? []
    }

    var appsForUrls: [App] {
        var seen: Set<App> = []

        return urls.flatMap { url in
            return apps.filter { app in
                url.matchesHost(app.host)
            }
        }
        .filter {
            !browsers.contains($0.app) && seen.insert($0).inserted
        }
    }

    var visibleBrowsers: [URL] {
        browsers.filter { !hiddenBrowsers.contains($0) }
    }

    var appEntries: [PromptEntry] {
        appsForUrls
            .filter { Bundle(url: $0.app) != nil }
            .map { .app($0) }
    }

    var listedBrowsers: [URL] {
        visibleBrowsers.filter { Bundle(url: $0) != nil }
    }

    var browserEntries: [PromptEntry] {
        listedBrowsers.map { .browser($0) }
    }

    /// Every row, in the order shown. Containers and profiles are chips
    /// under their browser's row, not rows of their own.
    var entries: [PromptEntry] {
        appsAtTop ? appEntries + browserEntries : browserEntries + appEntries
    }

    /// A browser's containers or profiles, shown as chips under its row.
    func variantEntries(for browser: URL) -> [PromptEntry] {
        (variants[BrowserUtil.settingsKey(for: browser)] ?? [])
            .map { .variant(browser, $0) }
    }

    var selectedEntry: PromptEntry? {
        if let selectedID {
            if let entry = entries.first(where: { $0.id == selectedID }) {
                return entry
            }
            for browser in listedBrowsers {
                if let entry = variantEntries(for: browser).first(where: { $0.id == selectedID }) {
                    return entry
                }
            }
        }
        return entries.first
    }

    /// The row holding the selection: the selection itself, or for a chip
    /// the row of its browser.
    var selectedRowIndex: Int {
        guard let selected = selectedEntry else {
            return 0
        }
        let rowID: String
        if case .variant(let browser, _) = selected {
            rowID = PromptEntry.browser(browser).id
        } else {
            rowID = selected.id
        }
        return entries.firstIndex { $0.id == rowID } ?? 0
    }

    /// The link an "always" rule would be made from: only when exactly one
    /// link is checked, so a rule is never saved for sites by surprise.
    var ruleURL: URL? {
        let checked = queue.checkedItems
        guard checked.count == 1, checked[0].urls.count == 1 else {
            return nil
        }
        return checked[0].urls[0]
    }

    var ruleHost: String? {
        guard let host = ruleURL?.host(), !host.isEmpty else {
            return nil
        }
        return host
    }

    /// ↑↓: move between rows.
    func moveSelection(by offset: Int) -> PromptEntry? {
        let list = entries
        guard !list.isEmpty else {
            return nil
        }

        let next = list[min(max(selectedRowIndex + offset, 0), list.count - 1)]
        selectedID = next.id
        return next
    }

    /// ←→: move between a browser and its container or profile chips.
    func moveAcross(by offset: Int) -> PromptEntry? {
        let browser: URL
        switch selectedEntry {
        case .browser(let url)?, .variant(let url, _)?:
            browser = url
        default:
            return nil
        }

        let line = [PromptEntry.browser(browser)] + variantEntries(for: browser)
        guard line.count > 1, let index = line.firstIndex(where: { $0.id == selectedEntry?.id }) else {
            return nil
        }

        let next = line[min(max(index + offset, 0), line.count - 1)]
        selectedID = next.id
        return next
    }

    func open(_ entry: PromptEntry, isIncognito: Bool) {
        switch entry {
        case .app(let app):
            openUrlsInApp(app: app)
        case .browser(let browser):
            open(browser, variant: nil, isIncognito: isIncognito)
        case .variant(let browser, let variant):
            open(browser, variant: variant, isIncognito: isIncognito)
        }
    }

    /// Open every checked link in a browser, container or profile.
    func open(_ browser: URL, variant: BrowserVariant?, isIncognito: Bool) {
        let checked = queue.checkedItems
        guard !checked.isEmpty else {
            return
        }

        // A rule can't say "private window", so private opens are not saved.
        if alwaysUseChoice && !isIncognito {
            saveRule(app: browser, variant: variant)
        }

        let othersWaiting = queue.items.count > checked.count
        BrowserUtil.openURL(
            checked.flatMap(\.urls),
            app: browser,
            isIncognito: isIncognito,
            variant: variant,
            // Stay in front while other links are still waiting.
            activates: !othersWaiting
        )
        finish(removing: checked)
    }

    /// Remember the choice as a rule, so links to this host skip the picker.
    func saveRule(app: URL, variant: BrowserVariant?) {
        guard let url = ruleURL, let regex = Rule.hostPattern(for: url) else {
            return
        }

        rules.removeAll { $0.regex == regex }
        rules.append(Rule(regex: regex, app: app, variant: variant))
    }

    /// Apps handle one site, so they open the link shown, not the checked set.
    func openUrlsInApp(app: App) {
        guard let current = queue.current else {
            return
        }

        let urls =
            if app.schemeOverride.isEmpty {
                current.urls
            } else {
                current.urls.map {
                    let url = NSURLComponents.init(
                        url: $0,
                        resolvingAgainstBaseURL: true
                    )
                    url!.scheme = app.schemeOverride

                    return url!.url!
                }
            }

        BrowserUtil.openURL(
            urls,
            app: app.app,
            isIncognito: false,
            activates: queue.items.count == 1
        )
        finish(removing: [current])
    }

    /// Drop opened links from the queue; close when nothing is left.
    func finish(removing items: [LinkQueue.Item]) {
        alwaysUseChoice = false
        queue.remove(items)
        if queue.items.isEmpty {
            dismiss()
        }
    }

    func skipCurrent() {
        alwaysUseChoice = false
        queue.skipCurrent()
        if queue.items.isEmpty {
            dismiss()
        }
    }

    func cancelAll() {
        queue.removeAll()
        dismiss()
    }

    func subtitle(for entry: PromptEntry) -> String? {
        switch entry {
        case .app(let app):
            return "Handles \(app.host)"
        case .browser(let browser):
            return BrowserUtil.versionDescription(for: browser)
        case .variant:
            return nil
        }
    }

    func copyLink() {
        let pasteboard = NSPasteboard.general
        pasteboard.declareTypes([.string], owner: nil)
        pasteboard.setString(urls.first?.absoluteString ?? "", forType: .string)

        if closeAfterCopy {
            dismiss()
        }
    }

    @ViewBuilder
    func rows(_ list: [PromptEntry]) -> some View {
        ForEach(list) { entry in
            VStack(alignment: .leading, spacing: 2) {
                PromptItem(
                    app: entry.appURL,
                    subtitle: subtitle(for: entry),
                    shortcut: shortcuts[BrowserUtil.settingsKey(for: entry.appURL)]
                ) {
                    if case .app = entry {
                        open(entry, isIncognito: false)
                    } else {
                        open(entry, isIncognito: NSEvent.modifierFlags.contains(.shift))
                    }
                }
                .id(entry.id)
                .buttonStyle(
                    SelectButtonStyle(
                        selected: entry.id == selectedEntry?.id
                    )
                )

                if case .browser(let browser) = entry {
                    chips(for: browser)
                }
            }
        }
    }

    /// A browser's containers or profiles as one wrapping line of chips.
    @ViewBuilder
    func chips(for browser: URL) -> some View {
        let chips = variantEntries(for: browser)

        if !chips.isEmpty {
            FlowLayout(spacing: 6) {
                ForEach(chips) { chip in
                    if case .variant(_, let variant) = chip {
                        PromptVariantChip(
                            variant: variant,
                            selected: chip.id == selectedEntry?.id
                        ) {
                            open(chip, isIncognito: NSEvent.modifierFlags.contains(.shift))
                        }
                        .id(chip.id)
                    }
                }
            }
            .padding(.leading, 52)
            .padding(.trailing, 10)
            .padding(.bottom, 4)
        }
    }

    var header: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(urls.first?.host() ?? "Link")
                        .font(.system(size: 15, weight: .semibold))
                        .lineLimit(1)

                    if queue.items.count > 1 {
                        Text("1 of \(queue.items.count) queued")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.15))
                            .cornerRadius(9)
                    }
                }

                Text(urls.count > 1 ? "\(urls.count) links" : urls.first?.absoluteString ?? "")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .toolTip(urls.map(\.absoluteString).joined(separator: "\n"))
            }

            Spacer(minLength: 8)

            Button(action: copyLink) {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 13))
                    .frame(width: 26, height: 26)
                    .contentShape(.rect)
            }
            .buttonStyle(.borderless)
            .disabled(urls.isEmpty)
            .keyboardShortcut(
                KeyEquivalent("c"),
                modifiers: alternativeShortcut ? [.command] : [.command, .option]
            )
            .toolTip("Copy link")
        }
        .padding(.horizontal, 6)
    }

    /// The queued links, each with a checkbox. Shown when more than one is
    /// waiting.
    var queueList: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("LINKS \u{00B7} \(queue.checkedItems.count) OF \(queue.items.count) CHECKED")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)

                Spacer()

                Button("Check all") {
                    queue.checkAll()
                }
                .buttonStyle(.borderless)
                .font(.system(size: 11))
                .keyboardShortcut("a", modifiers: [.command])
                .disabled(queue.checkedItems.count == queue.items.count)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(queue.items) { item in
                        Toggle(
                            isOn: Binding(
                                get: { item.checked },
                                set: { _ in queue.toggle(item.id) }
                            )
                        ) {
                            HStack(spacing: 6) {
                                Text(item.urls.first?.host() ?? "Link")
                                    .fontWeight(.semibold)

                                Text(queueDetail(for: item))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)

                                Spacer(minLength: 4)

                                if item.id == queue.current?.id {
                                    Text("SHOWN")
                                        .font(.system(size: 9, weight: .semibold))
                                        .foregroundStyle(Color.accentColor)
                                }
                            }
                        }
                        .toggleStyle(.checkbox)
                        .focusable(false)
                        .font(.system(size: 12))
                        .padding(.vertical, 2)
                    }
                }
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { queueRowsHeight = $0 }
            }
            .frame(height: min(queueRowsHeight, Self.maximumQueueHeight))
        }
        .padding(8)
        .background(Color.secondary.opacity(0.1))
        .cornerRadius(8)
    }

    func queueDetail(for item: LinkQueue.Item) -> String {
        let path = item.urls.first.map { url -> String in
            let path = url.path(percentEncoded: false)
            let query = url.query(percentEncoded: false).map { "?" + $0 } ?? ""
            return (path.isEmpty ? "/" : path) + query
        } ?? ""
        let extra = item.urls.count > 1 ? " +\(item.urls.count - 1) more" : ""
        return [path + extra, item.source.map { "from \($0)" }]
            .compactMap { $0 }
            .joined(separator: " \u{00B7} ")
    }

    var actionLine: String {
        let count = queue.checkedItems.flatMap(\.urls).count
        return count == 0 ? "Check a link to open it" : count == 1 ? "Opens 1 link" : "Opens \(count) links"
    }

    var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            if queue.items.count > 1 {
                Text(actionLine)
                    .font(.system(size: 12, weight: .semibold))
            }

            Toggle(isOn: $alwaysUseChoice) {
                Text(
                    ruleHost.map { "Always use this choice for \($0)" }
                        ?? (queue.checkedItems.count > 1
                            ? "Always use this choice (check one link)"
                            : "Always use this choice for this site")
                )
                .lineLimit(1)
                .truncationMode(.middle)
            }
            .toggleStyle(.checkbox)
            .font(.system(size: 12))
            .focusable(false)
            .disabled(ruleHost == nil)
            .toolTip("Adds a rule in Preferences › Rules. Only for one checked link; not saved for private windows or apps.")

            FlowLayout(spacing: 8) {
                Text(queue.items.count > 1 ? "↵ open checked" : "↵ open")
                Text("⇧↵ private")
                Text("↑↓ move")
                if !variants.isEmpty {
                    Text("←→ containers")
                }
                Text(queue.items.count > 1 ? "esc skip shown" : "esc cancel")
                if queue.items.count > 1 {
                    Text("⌘. cancel all")
                }
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    var body: some View {
        VStack(spacing: 8) {
            header

            if queue.items.count > 1 {
                queueList
            }

            Divider()

            ScrollViewReader { scrollViewProxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        let first = appsAtTop ? appEntries : browserEntries
                        let second = appsAtTop ? browserEntries : appEntries

                        rows(first)

                        if !first.isEmpty && !second.isEmpty {
                            Divider()
                        }

                        rows(second)
                    }
                    .onGeometryChange(for: CGFloat.self, of: \.size.height) { rowsHeight = $0 }
                }
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { listHeight = $0 }
                .focusable()
                .focusEffectDisabledCompat()
                .focused($focused)
                .onMoveCommand { command in
                    let moved: PromptEntry?
                    switch command {
                    case .up: moved = moveSelection(by: -1)
                    case .down: moved = moveSelection(by: 1)
                    case .left: moved = moveAcross(by: -1)
                    case .right: moved = moveAcross(by: 1)
                    default: moved = nil
                    }
                    if let moved {
                        scrollViewProxy.scrollTo(moved.id, anchor: .center)
                    }
                }
                .background {
                    Button(action: {
                        if let entry = selectedEntry {
                            open(entry, isIncognito: false)
                        }
                    }) {}
                    .opacity(0)
                    .keyboardShortcut(.defaultAction)

                    Button(action: {
                        if let entry = selectedEntry {
                            open(entry, isIncognito: true)
                        }
                    }) {}
                    .opacity(0)
                    .keyboardShortcut(.return, modifiers: [.shift])

                    Button(action: skipCurrent) {}
                        .opacity(0)
                        .keyboardShortcut(.cancelAction)

                    Button(action: cancelAll) {}
                        .opacity(0)
                        .keyboardShortcut(".", modifiers: [.command])
                }
                .onAppear {
                    variants = BrowserUtil.loadVariants(for: visibleBrowsers)
                    focused.toggle()
                    withAnimation(.interactiveSpring(duration: 0.3)) {
                        opacityAnimation = 1
                    }
                }
                .scrollEdgeEffectDisabledCompat()
            }

            Divider()

            footer
        }
        .padding(12)
        .frame(
            maxWidth: .infinity,
            maxHeight: .infinity
        )
        .onGeometryChange(for: CGFloat.self, of: \.size.height) { pickerHeight = $0 }
        .onChange(of: fittedHeight) { fitHeight($0) }
        .background(BlurredView())
        .opacity(opacityAnimation)
        .edgesIgnoringSafeArea(.all)
    }
}

#Preview {
    PromptView(queue: LinkQueue(), dismiss: {}, fitHeight: { _ in })
}
