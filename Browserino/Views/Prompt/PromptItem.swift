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
