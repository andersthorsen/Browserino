//
//  BrowserinoApp.swift
//  Browserino
//
//  Created by Aleksandr Strizhnev on 06.06.2024.
//

import SwiftUI
import Foundation
import Combine

class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var selectorWindow: BrowserinoWindow?
    private var preferencesWindow: NSWindow?
    
    @AppStorage("rules") private var rules: [Rule] = []
    @AppStorage("showInMenuBar") private var showInMenuBar: Bool = true
    
    var statusMenu: NSMenu!
    var statusBarItem: NSStatusItem!
    var waitingLinksItem: NSMenuItem?

    /// Links waiting in the picker. Kept when the picker closes because
    /// another app came forward; the menu bar shows how many.
    let linkQueue = LinkQueue()
    private var queueObserver: AnyCancellable?
    
    func applicationDidFinishLaunching(_ aNotification: Notification) {
        BrowserUtil.migrateSettingsKeysIfNeeded()
        setupStatusBar()

        queueObserver = linkQueue.$items
            .receive(on: RunLoop.main)
            .sink { [weak self] items in
                self?.updateQueueIndicator(count: items.count)
            }
        
        UserDefaults.standard.addObserver(self, forKeyPath: "showInMenuBar", options: [.new], context: nil)
        
        if UserDefaults.standard.object(forKey: "browsers") == nil {
            openPreferences()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        self.openPreferences()
        return true
    }
    
    func setupStatusBar() {
        if showInMenuBar {
            if statusBarItem == nil {
                statusBarItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
                let statusButton = statusBarItem!.button
                statusButton!.image = NSImage.menuIcon
                
                let preferences = NSMenuItem(title: "Preferences...", action: #selector(openPreferences), keyEquivalent: "")
                let quit = NSMenuItem(title: "Quit", action: #selector(quitApp), keyEquivalent: "")
                let waiting = NSMenuItem(title: "No waiting links", action: #selector(showPicker), keyEquivalent: "")
                waitingLinksItem = waiting

                statusMenu = NSMenu()
                statusMenu!.autoenablesItems = false

                statusMenu!.addItem(waiting)
                statusMenu!.addItem(.separator())
                statusMenu!.addItem(preferences)
                statusMenu!.addItem(.separator())
                statusMenu!.addItem(quit)
                
                statusBarItem!.menu = statusMenu!
                updateQueueIndicator(count: linkQueue.items.count)
            }
        } else {
            if statusBarItem != nil {
                NSStatusBar.system.removeStatusItem(statusBarItem!)
                statusBarItem = nil
                waitingLinksItem = nil
            }
        }
    }
    
    /// Show the number of waiting links next to the menu bar icon, and a
    /// menu item that brings the picker back.
    func updateQueueIndicator(count: Int) {
        if let button = statusBarItem?.button {
            button.imagePosition = .imageLeading
            button.title = count > 0 ? " \(count)" : ""
        }
        waitingLinksItem?.title = count == 0
            ? "No waiting links"
            : count == 1 ? "Show 1 waiting link" : "Show \(count) waiting links"
        waitingLinksItem?.isEnabled = count > 0
    }

    override func observeValue(forKeyPath keyPath: String?, of object: Any?, change: [NSKeyValueChangeKey : Any]?, context: UnsafeMutableRawPointer?) {
        if keyPath == "showInMenuBar" {
            setupStatusBar()
            NSApp.setActivationPolicy(.accessory)
        }
    }
    
    deinit {
        UserDefaults.standard.removeObserver(self, forKeyPath: "showInMenuBar")
    }
    
    func application(_ application: NSApplication, willContinueUserActivityWithType userActivityType: String) -> Bool {
        if userActivityType == NSUserActivityTypeBrowsingWeb {
            return true
        }
        
        return false
    }
    
    func application(_ application: NSApplication, continue userActivity: NSUserActivity, restorationHandler: @escaping ([any NSUserActivityRestoring]) -> Void) -> Bool {
        if let url = userActivity.webpageURL {
            self.application(application, open: [url])
            return true
        }
        
        return false
    }
    
    @objc func quitApp() {
        NSApplication.shared.terminate(nil)
    }
    
    @objc func openPreferences() {
        if preferencesWindow == nil {
            preferencesWindow = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 700, height: 500),
                styleMask: [.miniaturizable, .closable, .resizable, .titled],
                backing: .buffered,
                defer: false
            )
        }
        
        preferencesWindow!.center()
        preferencesWindow!.title = "Preferences"
        preferencesWindow!.contentView = NSHostingView(rootView: PreferencesView())
        
        preferencesWindow!.isReleasedWhenClosed = false
        preferencesWindow!.titlebarAppearsTransparent = true
        
        preferencesWindow!.contentMinSize = NSSize(width: 700, height: 500)
        
        preferencesWindow!.collectionBehavior = [.moveToActiveSpace, .fullScreenNone]
        
        NSApplication.shared.activate(ignoringOtherApps: true)
        
        preferencesWindow!.makeKeyAndOrderFront(nil)
        preferencesWindow!.orderFrontRegardless()
    }
    
    func application(_ application: NSApplication, open urls: [URL]) {
        var processedUrls = urls
        
        if urls.count == 1 {
            let url = urls.first!
            
            if url.scheme == "browserino" && url.host == "open" {
                if let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
                   let queryItems = components.queryItems,
                   let encodedUrl = queryItems.first(where: { $0.name == "url" })?.value,
                   let decodedData = Data(base64Encoded: encodedUrl),
                   let decodedUrlString = String(data: decodedData, encoding: .utf8),
                   let decodedUrl = URL(string: decodedUrlString) {
                    processedUrls = [decodedUrl]
                } else {
                    return
                }
            }
            
            let urlString = processedUrls.first!.absoluteString

            for rule in rules {
                let regex = try? Regex(rule.regex).ignoresCase()
                
                if let regex, urlString.firstMatch(of: regex) != nil {
                    BrowserUtil.openURL(
                        processedUrls,
                        app: rule.app,
                        isIncognito: false,
                        variant: rule.variant
                    )
                    return
                }
            }
        }
        
        linkQueue.add(processedUrls, source: senderAppName())
        showPicker()
    }

    /// The app that sent the link being handled, from the Apple event.
    func senderAppName() -> String? {
        guard let event = NSAppleEventManager.shared().currentAppleEvent,
              let sender = event.attributeDescriptor(forKeyword: AEKeyword(keySenderPIDAttr))
        else {
            return nil
        }

        let pid = pid_t(sender.int32Value)
        guard pid > 0, pid != ProcessInfo.processInfo.processIdentifier else {
            return nil
        }
        return NSRunningApplication(processIdentifier: pid)?.localizedName
    }

    /// Show the picker for the queued links. If it is already open, the
    /// new link has joined its queue, so just bring it forward.
    @objc func showPicker() {
        guard !linkQueue.items.isEmpty else {
            return
        }

        if selectorWindow == nil {
            selectorWindow = BrowserinoWindow()
        }

        if selectorWindow!.isVisible && selectorWindow!.contentView != nil {
            NSApplication.shared.activate(ignoringOtherApps: true)
            selectorWindow!.makeKeyAndOrderFront(nil)
            return
        }

        let screen = getScreenWithMouse()!.visibleFrame
        let margin = BrowserinoWindow.screenMargin

        selectorWindow?.setFrameOrigin(
            NSPoint(
                x: clamp(
                    min: screen.minX + margin,
                    max: screen.maxX - selectorWindow!.frame.width - margin,
                    value: NSEvent.mouseLocation.x - selectorWindow!.frame.width / 2
                ),
                y: clamp(
                    min: screen.minY + margin,
                    max: screen.maxY - selectorWindow!.frame.height - margin,
                    value: NSEvent.mouseLocation.y - (selectorWindow!.frame.height - 30)
                )
            )
        )
        
        NSApplication.shared.activate(ignoringOtherApps: true)
        selectorWindow!.deactivateDelay()
        
        selectorWindow!.contentView = NSHostingView(
            rootView: PromptView(
                queue: linkQueue,
                dismiss: { [weak self] in self?.dismissPicker() },
                fitHeight: { [weak self] height in
                    // Resize after the current layout pass has finished.
                    DispatchQueue.main.async {
                        self?.selectorWindow?.fitHeight(height)
                    }
                }
            )
        )
        
        selectorWindow!.makeKeyAndOrderFront(nil)
        selectorWindow!.isReleasedWhenClosed = false
        selectorWindow!.delegate = self
    }
    
    func clamp(min: CGFloat, max: CGFloat, value: CGFloat) -> CGFloat {
        CGFloat.minimum(CGFloat.maximum(min, value), max)
    }
    
    func windowDidResignKey(_ notification: Notification) {
        // hidesOnDeactivate is false while the picker is still opening.
        guard let selectorWindow, selectorWindow.hidesOnDeactivate else {
            return
        }

        // Decide once AppKit has finished moving focus, so the new key
        // window is known.
        DispatchQueue.main.async { [weak self] in
            guard let self, let selectorWindow = self.selectorWindow, selectorWindow.isVisible else {
                return
            }

            // Focus moved to another Browserino window, such as Settings
            // (bringing Browserino forward for a link often hands focus back
            // to it). Keep the picker: it floats above, and a click brings
            // it back.
            if NSApp.isActive, let keyWindow = NSApp.keyWindow, keyWindow !== selectorWindow {
                return
            }
            if selectorWindow.isKeyWindow {
                return
            }

            self.dismissPicker()
        }
    }

    func applicationDidResignActive(_ notification: Notification) {
        // Another app came forward (often the browser just chosen).
        dismissPicker()
    }

    func dismissPicker() {
        selectorWindow?.contentView = nil
        selectorWindow?.close()
    }
    
    func getScreenWithMouse() -> NSScreen? {
        let mouseLocation = NSEvent.mouseLocation
        let screens = NSScreen.screens
        let screenWithMouse = (screens.first { NSMouseInRect(mouseLocation, $0.frame, false) })
        
        return screenWithMouse
    }
}
