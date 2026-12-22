//  BrowserUtil.swift
//  Browserino
//
//  Created by byt3m4st3r.
//

import AppKit
import CryptoKit
import Foundation
import SwiftUI

class BrowserUtil {
    @AppStorage("directories") private static var directories: [Directory] = []
    @AppStorage("privateArgs") private static var privateArgs: [String: String] = [:]
    @AppStorage("shortcuts") private static var shortcuts: [String: String] = [:]
    @AppStorage("browsers") private static var browsers: [URL] = []
    @AppStorage("apps") private static var apps: [App] = []
    @AppStorage("settingsKeyedByPath") private static var settingsKeyedByPath = false
    /// Per copy of Firefox: the profile whose containers are listed (its
    /// path) and the container add-on's signing key, by `settingsKey(for:)`.
    @AppStorage("firefoxProfiles") static var firefoxProfileChoices: [String: String] = [:]
    @AppStorage("firefoxSigningKeys") static var firefoxSigningKeys: [String: String] = [:]
    /// Per copy of Firefox: whether to list containers, as a
    /// `FirefoxContainerMode` raw value. Missing means `.auto`.
    @AppStorage("firefoxContainerModes") static var firefoxContainerModes: [String: String] = [:]
    /// Per copy of Firefox: containers read from a profile folder the user
    /// chose, for when macOS blocks reading Firefox's data directly.
    @AppStorage("firefoxImportedProfiles") static var firefoxImportedProfiles: [String: ImportedFirefoxProfile] = [:]
    /// Per Chromium-based browser: profiles read from the folder the user
    /// chose, for when macOS blocks reading its data directly.
    @AppStorage("chromiumImportedProfiles") static var chromiumImportedProfiles: [String: [BrowserVariant]] = [:]

    /// The name to show for an app: its name in Finder, so two copies of the
    /// same browser ("Firefox Home.app", "Firefox Work.app") stay apart even
    /// though both bundles call themselves "Firefox".
    static func displayName(for app: URL) -> String {
        var name = FileManager.default.displayName(atPath: app.path)
        if name.hasSuffix(".app") {
            name = String(name.dropLast(4))
        }
        if name.isEmpty,
           let bundleName = Bundle(url: app)?.infoDictionary?["CFBundleName"] as? String {
            return bundleName
        }
        return name
    }

    /// A second line for the picker: the bundle's own name and version when
    /// the shown name differs ("Firefox 146" under "Firefox Work"), else the
    /// version alone.
    static func versionDescription(for app: URL) -> String? {
        guard let info = Bundle(url: app)?.infoDictionary else {
            return nil
        }

        let bundleName = info["CFBundleName"] as? String
        let version = info["CFBundleShortVersionString"] as? String
        let renamed = bundleName != nil && bundleName != displayName(for: app)

        switch (bundleName, version) {
        case let (name?, version?) where renamed:
            return "\(name) \(version)"
        case let (name?, nil) where renamed:
            return name
        case let (_, version?):
            return "Version \(version)"
        default:
            return nil
        }
    }

    /// The key that per-app settings (shortcuts, private arguments) are stored
    /// under. It is the app's path, not its bundle identifier, because copies
    /// of one browser share an identifier but need their own settings.
    static func settingsKey(for app: URL) -> String {
        app.standardizedFileURL.path
    }

    /// Settings used to be keyed by bundle identifier. Move them to path keys
    /// once. When several copies share an identifier, the first one in the
    /// list keeps the old shortcut (a key can only open one app); every copy
    /// keeps the private argument.
    static func migrateSettingsKeysIfNeeded() {
        guard !settingsKeyedByPath else {
            return
        }

        var newShortcuts = shortcuts.filter { $0.key.hasPrefix("/") }
        var newPrivateArgs = privateArgs.filter { $0.key.hasPrefix("/") }

        for app in browsers + apps.map(\.app) {
            guard let identifier = Bundle(url: app)?.bundleIdentifier else {
                continue
            }
            let key = settingsKey(for: app)

            if newShortcuts[key] == nil,
               let shortcut = shortcuts[identifier],
               !newShortcuts.values.contains(shortcut) {
                newShortcuts[key] = shortcut
            }
            if newPrivateArgs[key] == nil, let privateArg = privateArgs[identifier] {
                newPrivateArgs[key] = privateArg
            }
        }

        shortcuts = newShortcuts
        privateArgs = newPrivateArgs
        settingsKeyedByPath = true
    }

    static func loadBrowsers(
        oldBrowsers: [URL]
    ) -> [URL] {
        if directories.isEmpty {
            let defaultDirectory = Directory(directoryPath: "/Applications")
            directories.append(defaultDirectory)
        }
        
        let validDirectories = directories.map { $0.directoryPath }

        guard let url = URL(string: "https:") else {
            return []
        }

        let urlsForApplications = NSWorkspace.shared.urlsForApplications(toOpen: url)

        var filteredUrlsForApplications = urlsForApplications.filter { urlsForApplication in
            validDirectories.contains { urlsForApplication.path.hasPrefix($0) }
        }
        
        if let browserino = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "xyz.alexstrnik.Browserino") {
            filteredUrlsForApplications.removeAll { $0 == browserino }
        }

        if let safari = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Safari") {
            if !filteredUrlsForApplications.contains(safari) {
                filteredUrlsForApplications.append(safari)
            }
        }
        
        var oldPositions: [URL: Int] = [:]
        for (index, browser) in oldBrowsers.enumerated() {
            oldPositions[browser] = index
        }
        
        filteredUrlsForApplications.sort { browser1, browser2 in
            if let pos1 = oldPositions[browser1], let pos2 = oldPositions[browser2] {
                return pos1 < pos2
            }
            else if oldPositions[browser1] != nil {
                return true
            }
            else if oldPositions[browser2] != nil {
                return false
            }
            
            return true
        }
        
        return filteredUrlsForApplications
    }
    
    static func openURL(
        _ urls: [URL],
        app: URL,
        isIncognito: Bool,
        variant: BrowserVariant? = nil,
        activates: Bool = true
    ) {
        guard Bundle(url: app) != nil else {
            return
        }

        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = activates
        var arguments: [String] = []

        if isIncognito, let privateArg = privateArgs[settingsKey(for: app)] {
            arguments.append(privateArg)
        }

        switch variant?.kind {
        case .chromiumProfile:
            arguments.append("--profile-directory=\(variant!.value)")
            arguments += urls.map(\.absoluteString)
        case .firefoxContainer where !isIncognito:
            // Containers don't exist in private windows, so a private open
            // ignores the container.
            let signingKey = firefoxSigningKeys[settingsKey(for: app)]
            arguments += urls.compactMap {
                containerURL(for: $0, container: variant!.value, signingKey: signingKey)?.absoluteString
            }
        default:
            if !arguments.isEmpty {
                arguments += urls.map(\.absoluteString)
            }
        }

        // Arguments go to a new process, which hands the links to the
        // browser if it is already running.
        if !arguments.isEmpty {
            configuration.createsNewApplicationInstance = true
            configuration.arguments = arguments
        }

        NSWorkspace.shared.open(
            arguments.isEmpty ? urls : [],
            withApplicationAt: app,
            configuration: configuration
        )
    }
}

// MARK: - Containers and profiles

/// A way to open a browser beyond its default window: a Firefox container
/// (through the "Open external links in a container" add-on) or a
/// Chromium-based browser's profile.
struct BrowserVariant: Codable, Hashable, Identifiable {
    enum Kind: String, Codable {
        case firefoxContainer
        case chromiumProfile
    }

    var kind: Kind
    /// The container's name, or the profile's directory ("Profile 1").
    var value: String
    /// The name to show.
    var name: String
    /// A Firefox container colour name ("blue", "orange", …).
    var color: String?

    var id: String { "\(kind.rawValue):\(value)" }
}

/// Whether a copy of Firefox lists its containers in the picker.
enum FirefoxContainerMode: String, CaseIterable, Identifiable {
    /// When the container add-on is installed and enabled in the profile.
    case auto
    case always
    case never

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "Auto"
        case .always: return "Always"
        case .never: return "Never"
        }
    }
}

/// Whether Browserino can read a browser's data folder. macOS protects web
/// browsers' data; when it is blocked, the user picks the profile folder
/// in an Open dialog instead, which grants that one folder.
enum BrowserDataAccess {
    case readable
    case missing
    case blocked
}

/// What Browserino saved from a Firefox profile folder the user chose. The
/// container list rarely changes, so a copy is enough; "Re-import" updates it.
struct ImportedFirefoxProfile: Codable, Hashable {
    var path: String
    var containers: [BrowserVariant]
    var hasAddOn: Bool
}

/// A Firefox profile listed in profiles.ini.
struct FirefoxProfile: Hashable {
    var name: String
    var url: URL
    var isDefault: Bool
}

extension BrowserUtil {
    /// The "Open external links in a container" add-on, which opens
    /// ext+container: links.
    static let containerAddOnID = "{f069aec0-43c5-4bbf-b6b4-df95c4326b98}"

    static let firefoxIdentifiers: Set<String> = [
        "org.mozilla.firefox",
        "org.mozilla.firefoxdeveloperedition",
        "org.mozilla.nightly",
    ]

    /// Where each Chromium-based browser keeps its "Local State" file, under
    /// ~/Library/Application Support.
    static let chromiumSupportFolders: [String: String] = [
        "com.google.Chrome": "Google/Chrome",
        "com.google.Chrome.beta": "Google/Chrome Beta",
        "com.google.Chrome.dev": "Google/Chrome Dev",
        "com.google.Chrome.canary": "Google/Chrome Canary",
        "org.chromium.Chromium": "Chromium",
        "com.microsoft.edgemac": "Microsoft Edge",
        "com.microsoft.edgemac.Beta": "Microsoft Edge Beta",
        "com.brave.Browser": "BraveSoftware/Brave-Browser",
        "com.vivaldi.Vivaldi": "Vivaldi",
    ]

    static var applicationSupport: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support", isDirectory: true)
    }

    /// Whether a folder under ~/Library/Application Support can be read.
    static func dataAccess(forSupportFolder folder: String) -> BrowserDataAccess {
        let path = applicationSupport.appendingPathComponent(folder, isDirectory: true).path

        do {
            _ = try FileManager.default.contentsOfDirectory(atPath: path)
            return .readable
        } catch let error as NSError {
            let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError
            let missing = (error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError)
                || (underlying?.domain == NSPOSIXErrorDomain && underlying?.code == Int(ENOENT))
            return missing ? .missing : .blocked
        }
    }

    static var firefoxDataAccess: BrowserDataAccess {
        dataAccess(forSupportFolder: "Firefox")
    }

    /// True when macOS stops Browserino from reading the data of any of
    /// these browsers, so their profile folders have to be chosen by hand.
    static func isBrowserDataBlocked(for browsers: [URL]) -> Bool {
        browsers.contains { browser in
            let folder = isFirefox(browser) ? "Firefox" : chromiumSupportFolder(for: browser)
            return folder.map { dataAccess(forSupportFolder: $0) == .blocked } ?? false
        }
    }

    static func isFirefox(_ app: URL) -> Bool {
        firefoxIdentifiers.contains(Bundle(url: app)?.bundleIdentifier ?? "")
    }

    /// The profiles in Firefox's profiles.ini. Copies of Firefox share this
    /// list; which profile a copy uses is chosen in Preferences › Browsers.
    static func firefoxProfiles() -> [FirefoxProfile] {
        let firefox = applicationSupport.appendingPathComponent("Firefox", isDirectory: true)
        guard let ini = try? String(
            contentsOf: firefox.appendingPathComponent("profiles.ini"),
            encoding: .utf8
        ) else {
            return []
        }

        var profiles: [FirefoxProfile] = []
        var section: [String: String] = [:]
        var inProfile = false

        func flush() {
            if inProfile, let path = section["Path"] {
                let url = section["IsRelative"] == "0"
                    ? URL(fileURLWithPath: path, isDirectory: true)
                    : firefox.appendingPathComponent(path, isDirectory: true)
                profiles.append(
                    FirefoxProfile(
                        name: section["Name"] ?? url.lastPathComponent,
                        url: url,
                        isDefault: section["Default"] == "1"
                    )
                )
            }
            section = [:]
        }

        for rawLine in ini.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("[") && line.hasSuffix("]") {
                flush()
                inProfile = line.hasPrefix("[Profile")
            } else if let equals = line.firstIndex(of: "=") {
                let key = String(line[..<equals])
                let value = String(line[line.index(after: equals)...])
                section[key] = value
            }
        }
        flush()

        return profiles
    }

    /// The profile whose containers a copy of Firefox offers: the one chosen
    /// in Preferences, else the only or default profile.
    static func firefoxProfile(for app: URL) -> FirefoxProfile? {
        let profiles = firefoxProfiles()
        let chosen = firefoxProfileChoices[settingsKey(for: app)]

        if let chosen, !profiles.contains(where: { $0.url.path == chosen }) {
            let folder = URL(fileURLWithPath: chosen, isDirectory: true)
            if isFirefoxProfileFolder(folder) {
                return FirefoxProfile(name: folder.lastPathComponent, url: folder, isDefault: false)
            }
        }

        return profiles.first { $0.url.path == chosen }
            ?? profileLastUsed(by: app, among: profiles)
            ?? (profiles.count == 1 ? profiles.first : nil)
            ?? profiles.first { $0.isDefault }
            ?? profiles.first
    }

    /// Whether a folder looks like a Firefox profile.
    static func isFirefoxProfileFolder(_ folder: URL) -> Bool {
        FileManager.default.fileExists(atPath: folder.appendingPathComponent("prefs.js").path)
    }

    /// The Firefox app that last used a profile, from the LastPlatformDir
    /// line in the profile's compatibility.ini
    /// ("/Applications/Firefox Work.app/Contents/Resources").
    static func lastUsedApp(of profile: FirefoxProfile) -> URL? {
        guard let ini = try? String(
            contentsOf: profile.url.appendingPathComponent("compatibility.ini"),
            encoding: .utf8
        ),
            let line = ini.components(separatedBy: .newlines)
                .first(where: { $0.hasPrefix("LastPlatformDir=") }),
            let appEnd = line.range(of: ".app", options: .backwards)
        else {
            return nil
        }

        let path = String(line[line.index(line.startIndex, offsetBy: "LastPlatformDir=".count)..<appEnd.upperBound])
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    /// The profile a copy of Firefox used most recently, so each copy finds
    /// its own profile without asking.
    static func profileLastUsed(by app: URL, among profiles: [FirefoxProfile]) -> FirefoxProfile? {
        let key = settingsKey(for: app)
        let used = profiles.filter { profile in
            lastUsedApp(of: profile).map(settingsKey(for:)) == key
        }

        func modified(_ profile: FirefoxProfile) -> Date {
            let attributes = try? FileManager.default.attributesOfItem(
                atPath: profile.url.appendingPathComponent("compatibility.ini").path
            )
            return attributes?[.modificationDate] as? Date ?? .distantPast
        }

        return used.max { modified($0) < modified($1) }
    }

    static func firefoxContainerMode(for app: URL) -> FirefoxContainerMode {
        firefoxContainerModes[settingsKey(for: app)]
            .flatMap(FirefoxContainerMode.init(rawValue:)) ?? .auto
    }

    /// Whether the container add-on is installed and enabled in a profile,
    /// from the profile's extensions.json.
    static func hasContainerAddOn(in profile: FirefoxProfile) -> Bool {
        struct AddOn: Decodable {
            var id: String?
            var active: Bool?
        }
        struct Extensions: Decodable {
            var addons: [AddOn]
        }

        guard let data = try? Data(contentsOf: profile.url.appendingPathComponent("extensions.json")),
              let extensions = try? JSONDecoder().decode(Extensions.self, from: data)
        else {
            return false
        }

        return extensions.addons.contains {
            $0.id == containerAddOnID && $0.active == true
        }
    }

    /// The containers a copy of Firefox can offer, and whether its profile
    /// has the container add-on: read live when macOS allows it, else from
    /// the profile folder the user chose. Nil when neither is available.
    static func containerSource(for app: URL) -> (containers: [BrowserVariant], hasAddOn: Bool)? {
        if firefoxDataAccess == .readable, let profile = firefoxProfile(for: app) {
            return (firefoxContainers(in: profile), hasContainerAddOn(in: profile))
        }
        if let imported = firefoxImportedProfiles[settingsKey(for: app)] {
            return (imported.containers, imported.hasAddOn)
        }
        return nil
    }

    /// Whether a copy of Firefox lists containers, given its mode.
    static func showsContainers(for app: URL) -> Bool {
        switch firefoxContainerMode(for: app) {
        case .always:
            return true
        case .never:
            return false
        case .auto:
            return containerSource(for: app)?.hasAddOn ?? false
        }
    }

    /// Read and keep the containers of a profile folder the user picked in
    /// an Open dialog. Picking it is what lets Browserino read it when macOS
    /// otherwise blocks Firefox's data. Nil if it isn't a readable profile.
    static func importFirefoxProfile(at folder: URL, for app: URL) -> ImportedFirefoxProfile? {
        guard FileManager.default.isReadableFile(atPath: folder.appendingPathComponent("prefs.js").path) else {
            return nil
        }

        let profile = FirefoxProfile(name: folder.lastPathComponent, url: folder, isDefault: false)
        let imported = ImportedFirefoxProfile(
            path: folder.path,
            containers: firefoxContainers(in: profile),
            hasAddOn: hasContainerAddOn(in: profile)
        )
        firefoxImportedProfiles[settingsKey(for: app)] = imported
        return imported
    }

    /// The containers in a Firefox profile's containers.json. Built-in
    /// containers have no name in the file, only a localisation id.
    static func firefoxContainers(in profile: FirefoxProfile) -> [BrowserVariant] {
        guard let data = try? Data(contentsOf: profile.url.appendingPathComponent("containers.json")) else {
            return []
        }
        return firefoxContainers(fromJSON: data)
    }

    /// The containers in a containers.json. Built-in containers have no
    /// stored name: older files give a label ID ("userContextPersonal.label"
    /// under l10nID, or "user-context-personal" under l10nId), and newer
    /// ones (version 9) give only their number, 1–4. Hidden ones
    /// (public: false) are Firefox's own.
    static func firefoxContainers(fromJSON data: Data) -> [BrowserVariant] {
        struct Identity: Decodable {
            var userContextId: UInt32?
            var name: String?
            var l10nID: String?
            var l10nId: String?
            var color: String?
            var `public`: Bool?
        }
        struct Containers: Decodable {
            var identities: [Identity]
        }

        guard let containers = try? JSONDecoder().decode(Containers.self, from: data) else {
            return []
        }

        return containers.identities.compactMap { identity in
            guard identity.public ?? true else {
                return nil
            }
            let stored = identity.name?.trimmingCharacters(in: .whitespaces)
            let name = (stored?.isEmpty == false ? stored : nil)
                ?? (identity.l10nId ?? identity.l10nID).flatMap { builtInContainerName(fromLabelID: $0) }
                ?? identity.userContextId.flatMap { builtInContainerNames[$0] }
            guard let name, !name.isEmpty else {
                return nil
            }
            return BrowserVariant(
                kind: .firefoxContainer,
                value: name,
                name: name,
                color: identity.color
            )
        }
    }

    /// Firefox's built-in containers by number.
    static let builtInContainerNames: [UInt32: String] = [
        1: "Personal",
        2: "Work",
        3: "Banking",
        4: "Shopping",
    ]

    /// "user-context-personal" or "userContextPersonal.label" → "Personal".
    static func builtInContainerName(fromLabelID id: String) -> String? {
        var key = id
        for prefix in ["user-context-", "userContext"] where key.hasPrefix(prefix) {
            key.removeFirst(prefix.count)
        }
        if key.hasSuffix(".label") {
            key.removeLast(".label".count)
        }
        let words = key
            .replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: "([a-z])([A-Z])", with: "$1 $2", options: .regularExpression)
            .split(separator: " ")
        guard !words.isEmpty else {
            return nil
        }
        return words.map { $0.prefix(1).uppercased() + $0.dropFirst().lowercased() }.joined(separator: " ")
    }

    static func chromiumSupportFolder(for app: URL) -> String? {
        Bundle(url: app)?.bundleIdentifier.flatMap { chromiumSupportFolders[$0] }
    }

    static func isChromium(_ app: URL) -> Bool {
        chromiumSupportFolder(for: app) != nil
    }

    /// Every profile listed in a Chromium "Local State" file, in the
    /// browser's own order. Nil if the file can't be read.
    static func chromiumProfiles(inLocalState file: URL) -> [BrowserVariant]? {
        struct ProfileInfo: Decodable {
            var name: String?
        }
        struct LocalState: Decodable {
            struct Profile: Decodable {
                var info_cache: [String: ProfileInfo]?
                var profiles_order: [String]?
            }
            var profile: Profile?
        }

        guard let data = try? Data(contentsOf: file),
              let state = try? JSONDecoder().decode(LocalState.self, from: data)
        else {
            return nil
        }

        let cache = state.profile?.info_cache ?? [:]
        let order = state.profile?.profiles_order ?? []
        let directories = order.filter { cache[$0] != nil }
            + cache.keys.filter { !order.contains($0) }.sorted()

        return directories.map { directory in
            BrowserVariant(
                kind: .chromiumProfile,
                value: directory,
                name: cache[directory]?.name ?? directory
            )
        }
    }

    /// The profiles of a Chromium-based browser: read live when macOS allows
    /// it, else from the folder the user chose. Empty when there is only
    /// one, since there is nothing to choose.
    static func chromiumProfiles(for app: URL) -> [BrowserVariant] {
        guard let folder = chromiumSupportFolder(for: app) else {
            return []
        }

        let profiles: [BrowserVariant]
        if dataAccess(forSupportFolder: folder) == .readable {
            profiles = chromiumProfiles(
                inLocalState: applicationSupport
                    .appendingPathComponent(folder, isDirectory: true)
                    .appendingPathComponent("Local State")
            ) ?? []
        } else {
            profiles = chromiumImportedProfiles[settingsKey(for: app)] ?? []
        }

        return profiles.count > 1 ? profiles : []
    }

    /// Read and keep the profile list from a browser folder the user picked
    /// in an Open dialog (the one holding "Local State"). Nil if unreadable.
    static func importChromiumProfiles(at folder: URL, for app: URL) -> [BrowserVariant]? {
        guard let profiles = chromiumProfiles(inLocalState: folder.appendingPathComponent("Local State")) else {
            return nil
        }
        chromiumImportedProfiles[settingsKey(for: app)] = profiles
        return profiles
    }

    /// The containers or profiles to offer for each browser, keyed by
    /// `settingsKey(for:)`. Firefox containers follow each copy's mode, since
    /// opening them needs an add-on.
    static func loadVariants(for browsers: [URL]) -> [String: [BrowserVariant]] {
        var result: [String: [BrowserVariant]] = [:]

        for browser in browsers {
            let variants: [BrowserVariant]
            if isFirefox(browser) {
                variants = showsContainers(for: browser)
                    ? containerSource(for: browser)?.containers ?? []
                    : []
            } else {
                variants = chromiumProfiles(for: browser)
            }

            if !variants.isEmpty {
                result[settingsKey(for: browser)] = variants
            }
        }

        return result
    }

    /// The link the container add-on handles:
    /// ext+container:name=<container>&url=<link>[&signature=<hmac>]
    ///
    /// Without a signature the add-on asks before opening, so a forged link
    /// can't silently open a site in a container. With the add-on's signing
    /// key (from its settings) the link opens straight away.
    static func containerURL(for url: URL, container: String, signingKey: String? = nil) -> URL? {
        let link = addOnNormalizedLink(url)
        var query = "name=\(formEncode(container))&url=\(formEncode(link))"

        if let signingKey, !signingKey.isEmpty,
           let signature = containerSignature(container: container, link: link, hexKey: signingKey) {
            query += "&signature=\(signature)"
        }

        return URL(string: "ext+container:" + query)
    }

    /// HMAC-SHA256 of the sorted query string the add-on rebuilds from the
    /// link ("name=…&url=…"), as lowercase hex.
    static func containerSignature(container: String, link: String, hexKey: String) -> String? {
        let hex = hexKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard hex.count.isMultiple(of: 2), !hex.isEmpty else {
            return nil
        }

        var keyBytes: [UInt8] = []
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            guard let byte = UInt8(hex[index..<next], radix: 16) else {
                return nil
            }
            keyBytes.append(byte)
            index = next
        }

        let payload = "name=\(formEncode(container))&url=\(formEncode(link))"
        let code = HMAC<SHA256>.authenticationCode(
            for: Data(payload.utf8),
            using: SymmetricKey(data: keyBytes)
        )
        return code.map { String(format: "%02x", $0) }.joined()
    }

    /// application/x-www-form-urlencoded, byte for byte as a browser's
    /// URLSearchParams writes it, so the signature matches the add-on's.
    static func formEncode(_ value: String) -> String {
        var encoded = ""
        for byte in value.utf8 {
            switch byte {
            case 0x2A, 0x2D, 0x2E, 0x5F, 0x30...0x39, 0x41...0x5A, 0x61...0x7A:
                encoded.append(Character(UnicodeScalar(byte)))
            case 0x20:
                encoded.append("+")
            default:
                encoded += String(format: "%%%02X", byte)
            }
        }
        return encoded
    }

    /// The add-on signs the link as a browser normalises it. Apply the
    /// common cases (lowercase scheme and host, "/" for an empty path); if a
    /// link still differs, the add-on just asks before opening it.
    static func addOnNormalizedLink(_ url: URL) -> String {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.host != nil
        else {
            return url.absoluteString
        }

        components.scheme = components.scheme?.lowercased()
        components.host = components.host?.lowercased()
        if components.path.isEmpty {
            components.path = "/"
        }
        return components.url?.absoluteString ?? url.absoluteString
    }
}
