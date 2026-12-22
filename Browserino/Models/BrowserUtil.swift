//  BrowserUtil.swift
//  Browserino
//
//  Created by byt3m4st3r.
//

import AppKit
import Foundation
import SwiftUI

class BrowserUtil {
    @AppStorage("directories") private static var directories: [Directory] = []
    @AppStorage("privateArgs") private static var privateArgs: [String: String] = [:]
    @AppStorage("shortcuts") private static var shortcuts: [String: String] = [:]
    @AppStorage("browsers") private static var browsers: [URL] = []
    @AppStorage("apps") private static var apps: [App] = []
    @AppStorage("settingsKeyedByPath") private static var settingsKeyedByPath = false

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
    
    static func openURL(_ urls: [URL], app: URL, isIncognito: Bool) {
        guard Bundle(url: app) != nil else {
            return
        }
        
        let configuration = NSWorkspace.OpenConfiguration()
        
        if isIncognito, let privateArg = privateArgs[settingsKey(for: app)] {
            configuration.createsNewApplicationInstance = true
            configuration.arguments = [privateArg] + urls.map(\.absoluteString)
        }
        
        NSWorkspace.shared.open(
            isIncognito ? [] : urls,
            withApplicationAt: app,
            configuration: configuration
        )
    }
}
