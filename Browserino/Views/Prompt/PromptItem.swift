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

/// A container or profile, shown as a chip under its browser's row. One
/// click opens the link there.
struct PromptVariantChip: View {
    var variant: BrowserVariant
    var selected: Bool
    var action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let color = Self.color(for: variant.color) {
                    Circle()
                        .fill(color)
                        .frame(width: 9, height: 9)
                        .overlay(Circle().stroke(Color.white.opacity(selected ? 0.8 : 0), lineWidth: 1))
                } else {
                    Image(systemName: "person.crop.circle")
                        .font(.system(size: 11))
                }

                Text(variant.name)
                    .font(.system(size: 12))
                    .lineLimit(1)
            }
            .padding(.leading, 8)
            .padding(.trailing, 10)
            .frame(height: 26)
            .foregroundStyle(selected ? Color.white : Color.primary)
            .background(selected ? Color.accentColor : Color.secondary.opacity(0.15))
            .overlay(
                Capsule().stroke(Color.accentColor.opacity(isHovered && !selected ? 1 : 0), lineWidth: 1)
            )
            .clipShape(Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .toolTip(variant.kind == .firefoxContainer ? "Open in the \(variant.name) container" : "Open in the \(variant.name) profile")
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
        case "toolbar", "gray", "grey": return .gray
        default: return nil
        }
    }
}

/// Lays children out left to right, wrapping onto new lines.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, maxWidth: proposal.width ?? .infinity)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(subviews, maxWidth: bounds.width) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(
                    at: CGPoint(x: x, y: y + (row.height - size.height) / 2),
                    proposal: ProposedViewSize(size)
                )
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(_ subviews: Subviews, maxWidth: CGFloat) -> [Row] {
        var rows: [Row] = []
        var current = Row()

        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = current.indices.isEmpty ? size.width : current.width + spacing + size.width

            if !current.indices.isEmpty && needed > maxWidth {
                rows.append(current)
                current = Row()
            }

            current.width = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }

        if !current.indices.isEmpty {
            rows.append(current)
        }
        return rows
    }
}
