//
//  Rule.swift
//  Browserino
//
//  Created by Aleksandr Strizhnev on 02.12.2024.
//

import Foundation

struct Rule: Hashable, Codable {
    var regex: String
    var app: URL
    /// The container or profile to open in. Older saved rules have none.
    var variant: BrowserVariant?
}

extension Rule {
    /// A pattern that matches links to `url`'s host and its subdomains, on
    /// http or https, any port and path. Used by the picker's "Always use
    /// this choice" checkbox.
    static func hostPattern(for url: URL) -> String? {
        guard let host = url.host(), !host.isEmpty else {
            return nil
        }

        let escapedHost = NSRegularExpression.escapedPattern(for: host)
        return "^https?://([^/?#@]*\\.)?\(escapedHost)(:[0-9]+)?([/?#]|$)"
    }
}
