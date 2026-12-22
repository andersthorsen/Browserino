//
//  View+Tooltip.swift
//  Browserino
//
//  Created by Aleksandr Strizhnev on 12.10.2025.
//

import SwiftUI
import AppKit

struct Tooltip: NSViewRepresentable {
    let tooltip: String

    /// Shows the tooltip but lets clicks through to the view underneath;
    /// a plain NSView overlay swallowed them, so buttons with a tooltip
    /// could not be clicked.
    final class PassthroughView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? {
            nil
        }
    }

    func makeNSView(context: NSViewRepresentableContext<Tooltip>) -> NSView {
        let view = PassthroughView()
        view.toolTip = tooltip

        return view
    }

    func updateNSView(_ nsView: NSView, context: NSViewRepresentableContext<Tooltip>) {
        nsView.toolTip = tooltip
    }
}

public extension View {
    func toolTip(_ toolTip: String) -> some View {
        self.overlay(Tooltip(tooltip: toolTip))
    }
}
