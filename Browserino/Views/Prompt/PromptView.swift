//
//  PromptView.swift
//  Browserino
//
//  Created by Aleksandr Strizhnev on 06.06.2024.
//

import AppKit
import SwiftUI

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

    @AppStorage("copy_closeAfterCopy") private var closeAfterCopy: Bool = false
    @AppStorage("copy_alternativeShortcut") private var alternativeShortcut: Bool = false
    @AppStorage("apps_atTop") private var appsAtTop: Bool = true

    @ObservedObject var queue: LinkQueue
    /// Closes the picker.
    var dismiss: () -> Void

    /// The links of the request shown: the oldest in the queue.
    var urls: [URL] {
        queue.current?.urls ?? []
    }

    @State private var opacityAnimation = 0.0
    @State private var selected = 0
    @FocusState private var focused: Bool

    var appsForUrls: [App] {
        urls.flatMap { url in
            return apps.filter { app in
                url.matchesHost(app.host)
            }
        }
        .filter {
            !browsers.contains($0.app)
        }
    }

    var visibleBrowsers: [URL] {
        browsers.filter { !hiddenBrowsers.contains($0) }
    }

    /// Open every checked link in a browser.
    func openInBrowser(_ browser: URL, isIncognito: Bool) {
        let checked = queue.checkedItems
        guard !checked.isEmpty else {
            return
        }

        let othersWaiting = queue.items.count > checked.count
        BrowserUtil.openURL(
            checked.flatMap(\.urls),
            app: browser,
            isIncognito: isIncognito,
            // Keep the picker in front while other links are waiting.
            activates: !othersWaiting
        )
        finish(removing: checked)
    }

    /// Drop opened links from the queue; close when nothing is left.
    func finish(removing items: [LinkQueue.Item]) {
        queue.remove(items)
        if queue.items.isEmpty {
            dismiss()
        }
    }

    func skipCurrent() {
        queue.skipCurrent()
        if queue.items.isEmpty {
            dismiss()
        }
    }

    func cancelAll() {
        queue.removeAll()
        dismiss()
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

    /// The queued links, each with a checkbox. Shown when more than one is
    /// waiting.
    var queueList: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("\(queue.items.count) links waiting \u{00B7} \(queue.checkedItems.count) checked")
                    .font(.system(size: 11, weight: .semibold))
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
                VStack(alignment: .leading, spacing: 2) {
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

                                Text(detail(for: item))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                        }
                        .toggleStyle(.checkbox)
                        .focusable(false)
                        .font(.system(size: 12))
                    }
                }
            }
            .frame(maxHeight: 90)

            Text("Choosing a browser opens the checked links. esc skips the first, \u{2318}. cancels all.")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        }
        .padding(8)
        .background(Color.secondary.opacity(0.1))
        .cornerRadius(8)
    }

    func detail(for item: LinkQueue.Item) -> String {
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

    var body: some View {
        VStack {
            if queue.items.count > 1 {
                queueList
            }

            ScrollViewReader { scrollViewProxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        if !appsForUrls.isEmpty && appsAtTop {
                            ForEach(Array(appsForUrls.enumerated()), id: \.offset) { index, app in
                                if let bundle = Bundle(url: app.app) {
                                    PromptItem(
                                        browser: app.app,
                                        urls: urls,
                                        bundle: bundle,
                                        shortcut: shortcuts[bundle.bundleIdentifier!]
                                    ) {
                                        openUrlsInApp(app: app)
                                    }
                                    .id(index)
                                    .buttonStyle(
                                        SelectButtonStyle(
                                            selected: selected == index
                                        )
                                    )
                                }
                            }
                            
                            Divider()
                        }
                        
                        ForEach(Array(visibleBrowsers.enumerated()), id: \.offset) {
                            index, browser in
                            if let bundle = Bundle(url: browser) {
                                PromptItem(
                                    browser: browser,
                                    urls: urls,
                                    bundle: bundle,
                                    shortcut: shortcuts[bundle.bundleIdentifier!]
                                ) {
                                    openInBrowser(browser, isIncognito: NSEvent.modifierFlags.contains(.shift)
                                    )
                                }
                                .id(index + (appsAtTop ? appsForUrls.count : 0))
                                .buttonStyle(
                                    SelectButtonStyle(
                                        selected: selected == index + (appsAtTop ? appsForUrls.count : 0)
                                    )
                                )
                            }
                        }

                        if !appsForUrls.isEmpty && !appsAtTop {
                            Divider()

                            ForEach(Array(appsForUrls.enumerated()), id: \.offset) { index, app in
                                if let bundle = Bundle(url: app.app) {
                                    PromptItem(
                                        browser: app.app,
                                        urls: urls,
                                        bundle: bundle,
                                        shortcut: shortcuts[bundle.bundleIdentifier!]
                                    ) {
                                        openUrlsInApp(app: app)
                                    }
                                    .id(visibleBrowsers.count + index)
                                    .buttonStyle(
                                        SelectButtonStyle(
                                            selected: selected == visibleBrowsers.count + index
                                        )
                                    )
                                }
                            }
                        }
                    }
                }
                .focusable()
                .focusEffectDisabledCompat()
                .focused($focused)
                .onMoveCommand { command in
                    if command == .up {
                        selected = max(0, selected - 1)
                        scrollViewProxy.scrollTo(selected, anchor: .center)
                    } else if command == .down {
                        selected = min(visibleBrowsers.count + appsForUrls.count - 1, selected + 1)
                        scrollViewProxy.scrollTo(selected, anchor: .center)
                    }
                }
                .background {
                    Button(action: {
                        if appsAtTop {
                            if selected < appsForUrls.count {
                                openUrlsInApp(app: appsForUrls[selected])
                            } else {
                                openInBrowser(visibleBrowsers[selected - appsForUrls.count], isIncognito: false)
                            }
                        } else {
                            if selected < visibleBrowsers.count {
                                openInBrowser(visibleBrowsers[selected], isIncognito: false)
                            } else {
                                openUrlsInApp(app: appsForUrls[selected - visibleBrowsers.count])
                            }
                        }
                    }) {}
                    .opacity(0)
                    .keyboardShortcut(.defaultAction)

                    Button(action: {
                        if appsAtTop {
                            if selected < appsForUrls.count {
                                openUrlsInApp(app: appsForUrls[selected])
                            } else {
                                openInBrowser(visibleBrowsers[selected - appsForUrls.count], isIncognito: true)
                            }
                        } else {
                            if selected < visibleBrowsers.count {
                                openInBrowser(visibleBrowsers[selected], isIncognito: true)
                            } else {
                                openUrlsInApp(app: appsForUrls[selected - visibleBrowsers.count])
                            }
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
                .onReceive(queue.$items) { _ in
                    // The apps listed follow the link shown, so the row
                    // count can change when it does.
                    if selected >= visibleBrowsers.count + appsForUrls.count {
                        selected = 0
                    }
                }
                .onAppear {
                    focused.toggle()
                    withAnimation(.interactiveSpring(duration: 0.3)) {
                        opacityAnimation = 1
                    }
                }
                .scrollEdgeEffectDisabledCompat()
            }

            Divider()

            if let host = urls.first?.host() {
                Button(action: {
                    let pasteboard = NSPasteboard.general
                    pasteboard.declareTypes([.string], owner: nil)
                    pasteboard.setString(urls.first?.absoluteString ?? "", forType: .string)

                    if closeAfterCopy {
                        dismiss()
                    }
                }) {
                    Text(
                        host
                    )
                }
                .buttonStyle(.plain)
                .keyboardShortcut(
                    KeyEquivalent("c"),
                    modifiers: alternativeShortcut ? [.command] : [.command, .option]
                )
                .toolTip(urls.first?.absoluteString ?? "")
            }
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
    PromptView(queue: LinkQueue(), dismiss: {})
}
