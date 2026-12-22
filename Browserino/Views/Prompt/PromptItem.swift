//
//  PromptItem.swift
//  Browserino
//
//  Created by Aleksandr Strizhnev on 10.06.2024.
//

import SwiftUI

struct PromptItem: View {
    var app: URL
    var subtitle: String?
    var shortcut: String?
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(
                    nsImage: NSWorkspace.shared.icon(
                        forFile: app.path
                    )
                )
                .resizable()
                .frame(width: 32, height: 32)

                VStack(alignment: .leading, spacing: 1) {
                    Text(BrowserUtil.displayName(for: app))
                        .font(
                            .system(size: 14, weight: .semibold)
                        )
                        .lineLimit(1)

                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: 11))
                            .opacity(0.7)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }

                Spacer(minLength: 8)

                if let shortcut {
                    Text(shortcut.uppercased())
                        .font(.system(size: 12, weight: .semibold))
                        .frame(minWidth: 14)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(
                            Color.secondary.opacity(0.2)
                        )
                        .cornerRadius(5)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .if(shortcut != nil) {
            return $0.keyboardShortcut(
                KeyEquivalent(shortcut!.lowercased().first!),
                modifiers: [.shift]
            ).background {
                Button(action: action) {}
                    .opacity(0)
                    .keyboardShortcut(
                        KeyEquivalent(shortcut!.lowercased().first!),
                        modifiers: []
                    )
            }
        }
    }
}

/// A container or profile, listed under its browser while that browser is
/// selected.
struct PromptVariantItem: View {
    var variant: BrowserVariant
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let color = Self.color(for: variant.color) {
                    Circle()
                        .fill(color)
                        .frame(width: 9, height: 9)
                        .frame(width: 16)
                } else {
                    Image(systemName: "person.crop.circle")
                        .font(.system(size: 12))
                        .frame(width: 16)
                }

                Text(variant.name)
                    .font(.system(size: 13))
                    .lineLimit(1)

                Spacer(minLength: 8)
            }
            .padding(.leading, 52)
            .padding(.trailing, 10)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Firefox's container colour names.
    static func color(for name: String?) -> Color? {
        switch name {
        case "blue": return .blue
        case "turquoise": return .teal
        case "green": return .green
        case "yellow": return .yellow
        case "orange": return .orange
        case "red": return .red
        case "pink": return .pink
        case "purple": return .purple
        case "toolbar": return .gray
        default: return nil
        }
    }
}
