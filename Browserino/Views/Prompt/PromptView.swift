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

struct PromptView: View {
    @AppStorage("browsers") private var browsers: [URL] = []
    @AppStorage("hiddenBrowsers") private var hiddenBrowsers: [URL] = []
    @AppStorage("apps") private var apps: [App] = []
    @AppStorage("shortcuts") private var shortcuts: [String: String] = [:]
    @AppStorage("rules") private var rules: [Rule] = []

    @AppStorage("copy_closeAfterCopy") private var closeAfterCopy: Bool = false
    @AppStorage("copy_alternativeShortcut") private var alternativeShortcut: Bool = false
    @AppStorage("apps_atTop") private var appsAtTop: Bool = true

    let urls: [URL]

    @State private var opacityAnimation = 0.0
    @State private var selectedID: String?
    @State private var alwaysUseChoice = false
    @State private var variants: [String: [BrowserVariant]] = [:]
    @FocusState private var focused: Bool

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

    /// The browser whose containers or profiles are listed: the selected
    /// browser, or the browser of the selected container or profile.
    var expandedBrowser: URL? {
        let first = appsAtTop && !appEntries.isEmpty
            ? appEntries.first?.id
            : listedBrowsers.first.map { PromptEntry.browser($0).id }
        guard let id = selectedID ?? first else {
            return nil
        }

        return listedBrowsers.first {
            id == PromptEntry.browser($0).id
                || id.hasPrefix(PromptEntry.variantPrefix(for: $0))
        }
    }

    var browserEntries: [PromptEntry] {
        let expanded = expandedBrowser

        return listedBrowsers.flatMap { browser -> [PromptEntry] in
            var list: [PromptEntry] = [.browser(browser)]
            if browser == expanded {
                list += (variants[BrowserUtil.settingsKey(for: browser)] ?? [])
                    .map { .variant(browser, $0) }
            }
            return list
        }
    }

    /// Every row, in the order shown.
    var entries: [PromptEntry] {
        appsAtTop ? appEntries + browserEntries : browserEntries + appEntries
    }

    var selectedEntry: PromptEntry? {
        entries.first { $0.id == selectedID } ?? entries.first
    }

    /// The host an "always" rule would cover. Only offered for a single link.
    var ruleHost: String? {
        guard urls.count == 1, let host = urls.first?.host(), !host.isEmpty else {
            return nil
        }
        return host
    }

    func moveSelection(by offset: Int) -> PromptEntry? {
        let list = entries
        guard !list.isEmpty else {
            return nil
        }

        let current = list.firstIndex { $0.id == selectedEntry?.id } ?? 0
        let next = list[min(max(current + offset, 0), list.count - 1)]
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

    func open(_ browser: URL, variant: BrowserVariant?, isIncognito: Bool) {
        // A rule can't say "private window", so private opens are not saved.
        if alwaysUseChoice && !isIncognito {
            saveRule(app: browser, variant: variant)
        }
        BrowserUtil.openURL(
            urls,
            app: browser,
            isIncognito: isIncognito,
            variant: variant
        )
    }

    /// Remember the choice as a rule, so links to this host skip the picker.
    func saveRule(app: URL, variant: BrowserVariant?) {
        guard urls.count == 1, let url = urls.first, let regex = Rule.hostPattern(for: url) else {
            return
        }

        rules.removeAll { $0.regex == regex }
        rules.append(Rule(regex: regex, app: app, variant: variant))
    }

    func openUrlsInApp(app: App) {
        let urls =
            if app.schemeOverride.isEmpty {
                urls
            } else {
                urls.map {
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
            isIncognito: false
        )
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
            NSApplication.shared.keyWindow?.close()
        }
    }

    @ViewBuilder
    func rows(_ list: [PromptEntry]) -> some View {
        ForEach(list) { entry in
            Group {
                switch entry {
                case .variant(_, let variant):
                    PromptVariantItem(variant: variant) {
                        open(entry, isIncognito: NSEvent.modifierFlags.contains(.shift))
                    }
                case .browser:
                    PromptItem(
                        app: entry.appURL,
                        subtitle: subtitle(for: entry),
                        shortcut: shortcuts[BrowserUtil.settingsKey(for: entry.appURL)]
                    ) {
                        open(entry, isIncognito: NSEvent.modifierFlags.contains(.shift))
                    }
                case .app:
                    PromptItem(
                        app: entry.appURL,
                        subtitle: subtitle(for: entry),
                        shortcut: shortcuts[BrowserUtil.settingsKey(for: entry.appURL)]
                    ) {
                        open(entry, isIncognito: false)
                    }
                }
            }
            .id(entry.id)
            .buttonStyle(
                SelectButtonStyle(
                    selected: entry.id == selectedEntry?.id
                )
            )
        }
    }

    var header: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(urls.first?.host() ?? "Link")
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)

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

    var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: $alwaysUseChoice) {
                Text(
                    ruleHost.map { "Always use this choice for \($0)" }
                        ?? "Always use this choice for this site"
                )
                .lineLimit(1)
                .truncationMode(.middle)
            }
            .toggleStyle(.checkbox)
            .font(.system(size: 12))
            .focusable(false)
            .disabled(ruleHost == nil)
            .toolTip("Adds a rule in Preferences › Rules. Not saved for private windows or apps.")

            HStack(spacing: 12) {
                Text("↵ open")
                Text("⇧↵ private")
                Text("↑↓ move")
                Text("esc cancel")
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
                }
                .focusable()
                .focusEffectDisabledCompat()
                .focused($focused)
                .onMoveCommand { command in
                    let offset = command == .up ? -1 : command == .down ? 1 : 0
                    if offset != 0, let entry = moveSelection(by: offset) {
                        scrollViewProxy.scrollTo(entry.id, anchor: .center)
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

                    Button(action: {
                        NSApplication.shared.keyWindow?.close()
                    }) {}
                    .opacity(0)
                    .keyboardShortcut(.cancelAction)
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
        .background(BlurredView())
        .opacity(opacityAnimation)
        .edgesIgnoringSafeArea(.all)
    }
}

#Preview {
    PromptView(urls: [])
}
