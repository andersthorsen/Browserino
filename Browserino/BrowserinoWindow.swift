//
//  BrowserinoWindow.swift
//  Browserino
//
//  Created by Aleksandr Strizhnev on 06.06.2024.
//

import Foundation
import AppKit

class BrowserinoWindow: NSPanel {
    static let selectorWidth: CGFloat = 380
    static let selectorHeight: CGFloat = 340
    static let minimumWidth: CGFloat = 300
    /// Space kept between the picker and the edges of the screen.
    static let screenMargin: CGFloat = 20
    
    public convenience init() {
        self.init(
            contentRect: .init(x: 0, y: 0, width: Self.selectorWidth, height: Self.selectorHeight),
            styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView, .resizable],
            backing: .buffered,
            defer: false
        )
        
        self.titlebarAppearsTransparent = true
        self.titleVisibility = .hidden
        self.minSize = NSSize(width: Self.minimumWidth, height: 0)
        
        self.standardWindowButton(.miniaturizeButton)?.isHidden = true
        self.standardWindowButton(.closeButton)?.isHidden = true
        self.standardWindowButton(.zoomButton)?.isHidden = true
        
        // A new name so the larger default applies once to existing installs,
        // instead of the size saved for the old, smaller picker.
        self.setFrameAutosaveName("prompt_Size_v2")
        
        self.collectionBehavior = [.stationary, .ignoresCycle, .fullScreenAuxiliary, .canJoinAllSpaces]
        self.isOpaque = false
        self.level = NSWindow.Level(Int(CGShieldingWindowLevel()))
        self.isMovable = false
        self.deactivateDelay()
    }
    
    /// Make the picker as tall as its content, up to the height of the
    /// screen. The top edge stays put unless the bottom would leave the
    /// screen. Only the width can be resized by hand.
    func fitHeight(_ contentHeight: CGFloat) {
        guard let visibleFrame = screen?.visibleFrame else {
            return
        }

        let height = min(contentHeight.rounded(.up), visibleFrame.height - 2 * Self.screenMargin)
        minSize.height = height
        maxSize.height = height

        guard height != frame.height else {
            return
        }

        var fitted = frame
        fitted.origin.y = max(frame.maxY - height, visibleFrame.minY + Self.screenMargin)
        fitted.size.height = height
        setFrame(fitted, display: true)
    }

    func deactivateDelay() {
        self.hidesOnDeactivate = false
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(100)) {
            NSApplication.shared.activate(ignoringOtherApps: true)
            self.makeKeyAndOrderFront(nil)
            self.hidesOnDeactivate = true
        }
    }
}

extension NSPanel {
    open override var canBecomeKey: Bool { true }
}
