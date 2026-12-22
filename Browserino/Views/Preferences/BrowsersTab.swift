//
//  BrowsersTab.swift
//  Browserino
//
//  Created by Aleksandr Strizhnev on 10.06.2024.
//

import SwiftUI

struct BrowsersTab: View {
    @AppStorage("browsers") private var browsers: [URL] = []
    @AppStorage("hiddenBrowsers") private var hiddenBrowsers: [URL] = []
    @AppStorage("privateArgs") private var privateArgs: [String: String] = [:]

    /// Bundle identifiers used by more than one listed browser, e.g. two
    /// copies of Firefox. Those rows also show where each copy lives.
    private var sharedIdentifiers: Set<String> {
        var seen: Set<String> = []
        var shared: Set<String> = []
        for browser in browsers {
            guard let identifier = Bundle(url: browser)?.bundleIdentifier else {
                continue
            }
            if !seen.insert(identifier).inserted {
                shared.insert(identifier)
            }
        }
        return shared
    }

    private func move(from source: IndexSet, to destination: Int) {
        browsers.move(fromOffsets: source, toOffset: destination)
    }

    private func privateArg(for key: String) -> Binding<String> {
        return .init(
            get: { self.privateArgs[key, default: ""] },
            set: { self.privateArgs[key] = $0 })
    }

    var body: some View {
        VStack(alignment: .leading) {
            List {
                ForEach(Array(browsers.enumerated()), id: \.offset) { offset, browser in
                    if let bundle = Bundle(url: browser) {
                        HStack {
                            Text((offset + 1).formatted())
                                .font(
                                    .system(size: 16)
                                )
                                .frame(width: 30, alignment: .leading)

                            Image(nsImage: NSWorkspace.shared.icon(forFile: bundle.bundlePath))
                                .resizable()
                                .frame(width: 32, height: 32)

                            Spacer()
                                .frame(width: 8)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(BrowserUtil.displayName(for: bundle.bundleURL))
                                    .font(
                                        .system(size: 14)
                                    )

                                if sharedIdentifiers.contains(bundle.bundleIdentifier ?? "") {
                                    Text(bundle.bundleURL.deletingLastPathComponent().path)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                            }

                            Spacer()
                                .frame(width: 32)

                            TextField(
                                "Private argument",
                                text: privateArg(for: BrowserUtil.settingsKey(for: bundle.bundleURL))
                            )
                            .font(
                                .system(size: 14).monospaced()
                            )

                            Spacer()
                                .frame(width: 32)

                            ShortcutButton(
                                browserId: BrowserUtil.settingsKey(for: bundle.bundleURL)
                            )

                            Spacer()
                                .frame(width: 8)

                            Button(action: {
                                if let idx = hiddenBrowsers.firstIndex(of: browser) {
                                    hiddenBrowsers.remove(at: idx)
                                } else {
                                    hiddenBrowsers.append(browser)
                                }
                            }) {
                                Image(
                                    systemName: hiddenBrowsers.contains(browser)
                                        ? "eye.slash.fill" : "eye.fill")
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(10)
                    }
                }
                .onMove(perform: move)
            }
            .onAppear {
                if browsers.isEmpty {
                    browsers = BrowserUtil.loadBrowsers(
                        oldBrowsers: browsers
                    )
                }
            }

            Text(
                "Drag and drop to reorder. Press record to assign a shortcut. Click on eye to hide unwanted browsers from prompt"
            )
            .font(.subheadline)
            .foregroundStyle(.primary.opacity(0.5))
            .frame(maxWidth: .infinity)
        }
        .padding(.bottom, 20)
    }
}

#Preview {
    PreferencesView()
}
