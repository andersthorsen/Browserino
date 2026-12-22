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
    @State private var browserDataBlocked = false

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
                            } else if let folder = BrowserUtil.chromiumSupportFolder(for: browser),
                                      BrowserUtil.dataAccess(forSupportFolder: folder) == .blocked {
                                ChromiumProfileSettings(browser: browser, supportFolder: folder)
                            }
                        }
                        .padding(10)
                    }
                }
                .onMove(perform: move)
            }
            .onAppear {
                firefoxProfiles = BrowserUtil.firefoxProfiles()
                browserDataBlocked = BrowserUtil.isBrowserDataBlocked(for: browsers)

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
                if browserDataBlocked {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "lock")
                            .foregroundStyle(.secondary)
                        Text("macOS protects browsers\u{2019} data, so Browserino only reads a profile folder you choose, once. Use Re-import after adding containers or profiles.")
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.callout)
                    .padding(.bottom, 4)
                }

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
    @AppStorage("firefoxImportedProfiles") private var importedProfiles: [String: ImportedFirefoxProfile] = [:]

    @State private var importFailed = false

    private var canReadLive: Bool {
        BrowserUtil.firefoxDataAccess == .readable
    }

    private var imported: ImportedFirefoxProfile? {
        importedProfiles[key]
    }

    private var key: String {
        BrowserUtil.settingsKey(for: browser)
    }

    private static let otherFolderTag = "\u{1F}other"

    private var profileChoice: Binding<String> {
        .init(
            get: { BrowserUtil.firefoxProfile(for: browser)?.url.path ?? "" },
            set: { value in
                if value == Self.otherFolderTag {
                    // Let the menu close before the dialog opens.
                    DispatchQueue.main.async(execute: chooseOtherFolder)
                } else {
                    profileChoices[key] = value
                    importFailed = false
                }
            }
        )
    }

    /// The listed profiles, plus a folder chosen with "Other folder…".
    private var menuProfiles: [FirefoxProfile] {
        _ = profileChoices[key]
        guard let current = BrowserUtil.firefoxProfile(for: browser),
              !profiles.contains(where: { $0.url.path == current.url.path })
        else {
            return profiles
        }
        return profiles + [current]
    }

    /// Use a profile folder Firefox's own list doesn't name, such as one a
    /// copy is started with by path.
    private func chooseOtherFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Use Profile"
        panel.message = "Choose the profile folder of \(BrowserUtil.displayName(for: browser)). about:support in that Firefox shows it as Profile Folder."
        panel.directoryURL = BrowserUtil.firefoxProfile(for: browser)?.url.deletingLastPathComponent()

        guard panel.runModal() == .OK, let folder = panel.url else {
            return
        }
        if BrowserUtil.isFirefoxProfileFolder(folder) {
            profileChoices[key] = folder.standardizedFileURL.path
            importFailed = false
        } else {
            importFailed = true
        }
    }

    private var mode: Binding<FirefoxContainerMode> {
        .init(
            get: { BrowserUtil.firefoxContainerMode(for: browser) },
            set: { modes[key] = $0 == .auto ? nil : $0.rawValue }
        )
    }

    /// "work · Firefox Work (x9y8w7v6.work)": the profile's name, the copy
    /// of Firefox that last used it, and its folder name.
    private func profileLabel(_ profile: FirefoxProfile) -> String {
        let user = BrowserUtil.lastUsedApp(of: profile).map(BrowserUtil.displayName(for:))
        let name = [profile.name, user].compactMap { $0 }.joined(separator: " \u{00B7} ")
        return "\(name) (\(profile.url.lastPathComponent))"
    }

    /// What Auto found, shown next to the mode picker.
    private var detection: String {
        // Read the stored values so the label updates when they change.
        _ = (profileChoices[key], importedProfiles[key])

        guard let source = BrowserUtil.containerSource(for: browser) else {
            return canReadLive ? "no profile" : "choose a profile"
        }
        let count = source.containers.count
        let containers = count == 1 ? "1 container" : "\(count) containers"
        return (source.hasAddOn ? "add-on found" : "add-on not found") + " \u{00B7} " + containers
    }

    /// Ask for this copy's profile folder and read its containers once.
    private func chooseProfile() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Use Profile"
        panel.message = "Choose the profile folder of \(BrowserUtil.displayName(for: browser)). about:support in that Firefox shows it as Profile Folder."
        panel.directoryURL = imported.map { URL(fileURLWithPath: $0.path).deletingLastPathComponent() }
            ?? BrowserUtil.applicationSupport.appendingPathComponent("Firefox/Profiles", isDirectory: true)

        guard panel.runModal() == .OK, let folder = panel.url else {
            return
        }
        importFailed = BrowserUtil.importFirefoxProfile(at: folder, for: browser) == nil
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

            if !canReadLive {
                Button(imported == nil ? "Choose profile…" : "Re-import…", action: chooseProfile)

                ProfileHelpButton(
                    title: "Finding the profile of \(BrowserUtil.displayName(for: browser))",
                    steps: [
                        "In \(BrowserUtil.displayName(for: browser)), open about:support.",
                        "Next to Profile Folder, click Open Folder.",
                        "Click Choose profile\u{2026}, then drag that folder into the dialog, or press ⌘⇧G and paste its path.",
                    ],
                    copyText: "about:support"
                )

                Text(
                    importFailed
                        ? "That folder isn't a readable Firefox profile"
                        : imported.map { "\(URL(fileURLWithPath: $0.path).lastPathComponent): \($0.containers.count) containers" }
                            ?? "Not chosen yet"
                )
                .foregroundStyle(importFailed ? .red : .secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            } else {
                Picker("from", selection: profileChoice) {
                    ForEach(menuProfiles, id: \.url) { profile in
                        Text(profileLabel(profile)).tag(profile.url.path)
                    }
                    Divider()
                    Text("Other folder\u{2026}").tag(Self.otherFolderTag)
                }
                .pickerStyle(.menu)
                .fixedSize()

                if importFailed {
                    Text("That folder isn't a Firefox profile")
                        .foregroundStyle(.red)
                }

                ProfileHelpButton(
                    title: "Which profile is \(BrowserUtil.displayName(for: browser))?",
                    steps: [
                        "Each profile is marked with the copy of Firefox that last used it, and \(BrowserUtil.displayName(for: browser)) picks its own automatically.",
                        "To check, open about:support in \(BrowserUtil.displayName(for: browser)). Profile Folder ends with the folder name shown in brackets in this menu.",
                    ],
                    copyText: "about:support"
                )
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

/// An ⓘ button whose popover says how to find a browser's profile folder,
/// with a button that copies the page to open (about:support, …).
struct ProfileHelpButton: View {
    let title: String
    let steps: [String]
    let copyText: String

    @State private var isPresented = false
    @State private var copied = false

    var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            Image(systemName: "info.circle")
        }
        .buttonStyle(.borderless)
        .toolTip("How to find the right folder")
        .accessibilityLabel("How to find the right folder")
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 10) {
                Text(title)
                    .font(.headline)

                ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(index + 1).")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                        Text(step)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Button(copied ? "Copied" : "Copy \u{201C}\(copyText)\u{201D}") {
                    let pasteboard = NSPasteboard.general
                    pasteboard.declareTypes([.string], owner: nil)
                    pasteboard.setString(copyText, forType: .string)
                    copied = true
                }
            }
            .font(.system(size: 13))
            .padding(16)
            .frame(width: 340, alignment: .leading)
            .onDisappear { copied = false }
        }
    }
}

/// Lets a Chromium-based browser's profiles be read from a folder the user
/// picks, when macOS blocks reading them directly.
struct ChromiumProfileSettings: View {
    let browser: URL
    let supportFolder: String

    @AppStorage("chromiumImportedProfiles") private var importedProfiles: [String: [BrowserVariant]] = [:]
    @State private var importFailed = false

    private var imported: [BrowserVariant]? {
        importedProfiles[BrowserUtil.settingsKey(for: browser)]
    }

    /// The page that shows the profile path: edge://version in Edge,
    /// chrome://version in other Chromium browsers.
    private var versionPage: String {
        Bundle(url: browser)?.bundleIdentifier?.hasPrefix("com.microsoft.edge") == true
            ? "edge://version"
            : "chrome://version"
    }

    private var status: String {
        if importFailed {
            return "That folder has no profile list (Local State)"
        }
        guard let imported else {
            return "Not chosen yet \u{00B7} only needed if you use several profiles"
        }
        return imported.count == 1 ? "1 profile" : "\(imported.count) profiles"
    }

    private func chooseFolder() {
        let name = BrowserUtil.displayName(for: browser)
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Use Folder"
        panel.message = "Choose the \(name) folder that holds its profiles (it contains a file named \u{201C}Local State\u{201D})."
        panel.directoryURL = BrowserUtil.applicationSupport
            .appendingPathComponent(supportFolder, isDirectory: true)

        guard panel.runModal() == .OK, let folder = panel.url else {
            return
        }
        importFailed = BrowserUtil.importChromiumProfiles(at: folder, for: browser) == nil
    }

    var body: some View {
        HStack(spacing: 12) {
            Text("Profiles")

            Button(
                imported == nil ? "Choose \(BrowserUtil.displayName(for: browser)) folder\u{2026}" : "Re-import\u{2026}",
                action: chooseFolder
            )

            ProfileHelpButton(
                title: "Finding the folder of \(BrowserUtil.displayName(for: browser))",
                steps: [
                    "In \(BrowserUtil.displayName(for: browser)), open \(versionPage).",
                    "Profile Path ends in one profile, like \u{2026}/Default. Choose the folder above it, which holds \u{201C}Local State\u{201D}.",
                    "In the dialog, press ⌘⇧G and paste that folder\u{2019}s path.",
                ],
                copyText: versionPage
            )

            Text(status)
                .foregroundStyle(importFailed ? .red : .secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .font(.system(size: 12))
        .padding(.leading, 78)
    }
}

#Preview {
    PreferencesView()
}
