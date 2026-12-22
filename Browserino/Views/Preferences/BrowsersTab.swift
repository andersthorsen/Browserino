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

    @State private var firefoxProfiles: [FirefoxProfile] = []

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
                        VStack(alignment: .leading, spacing: 6) {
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

                            if BrowserUtil.isFirefox(browser) {
                                FirefoxContainerSettings(
                                    browser: browser,
                                    profiles: firefoxProfiles
                                )
                            }
                        }
                        .padding(10)
                    }
                }
                .onMove(perform: move)
            }
            .onAppear {
                firefoxProfiles = BrowserUtil.firefoxProfiles()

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

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Text("Firefox containers need this add-on in the profile:")
                        .foregroundStyle(.secondary)
                    Link(
                        "Open external links in a container",
                        destination: URL(string: "https://addons.mozilla.org/firefox/addon/open-url-in-container/")!
                    )
                }
                .font(.caption)

                Text("Chrome, Edge, Brave and Vivaldi profiles are listed when a browser has more than one.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 20)
        }
        .padding(.bottom, 20)
    }
}

/// Which profile's containers a copy of Firefox lists, and the container
/// add-on's signing key for that copy.
struct FirefoxContainerSettings: View {
    let browser: URL
    let profiles: [FirefoxProfile]

    @AppStorage("firefoxProfiles") private var profileChoices: [String: String] = [:]
    @AppStorage("firefoxSigningKeys") private var signingKeys: [String: String] = [:]
    @AppStorage("firefoxContainerModes") private var modes: [String: String] = [:]

    private var key: String {
        BrowserUtil.settingsKey(for: browser)
    }

    private var profileChoice: Binding<String> {
        .init(
            get: { profileChoices[key] ?? BrowserUtil.firefoxProfile(for: browser)?.url.path ?? "" },
            set: { profileChoices[key] = $0 }
        )
    }

    private var mode: Binding<FirefoxContainerMode> {
        .init(
            get: { BrowserUtil.firefoxContainerMode(for: browser) },
            set: { modes[key] = $0 == .auto ? nil : $0.rawValue }
        )
    }

    /// What Auto found, shown next to the mode picker.
    private var detection: String {
        let chosenPath = profileChoices[key]
        let profile = profiles.first { $0.url.path == chosenPath }
            ?? BrowserUtil.firefoxProfile(for: browser)

        guard let profile else {
            return "no profile"
        }
        return BrowserUtil.hasContainerAddOn(in: profile) ? "add-on found" : "add-on not found"
    }

    private var signingKey: Binding<String> {
        .init(
            get: { signingKeys[key, default: ""] },
            set: { signingKeys[key] = $0.isEmpty ? nil : $0 }
        )
    }

    var body: some View {
        HStack(spacing: 12) {
            Picker("Containers", selection: mode) {
                ForEach(FirefoxContainerMode.allCases) { mode in
                    Text(mode == .auto ? "Auto (\(detection))" : mode.title).tag(mode)
                }
            }
            .pickerStyle(.menu)
            .fixedSize()

            if profiles.isEmpty {
                Text("No Firefox profiles found")
                    .foregroundStyle(.secondary)
            } else {
                Picker("from", selection: profileChoice) {
                    ForEach(profiles, id: \.url) { profile in
                        Text(profile.name).tag(profile.url.path)
                    }
                }
                .pickerStyle(.menu)
                .fixedSize()
                .disabled(profiles.count < 2)
            }

            SecureField("Signing key (optional)", text: signingKey)
                .font(.system(size: 12).monospaced())
                .toolTip("Without it the add-on asks before opening each link. Copy it from the add-on's settings.")
                .disabled(mode.wrappedValue == .never)
        }
        .font(.system(size: 12))
        .padding(.leading, 78)
    }
}

#Preview {
    PreferencesView()
}
