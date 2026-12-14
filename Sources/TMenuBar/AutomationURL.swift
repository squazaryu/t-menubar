import Foundation

enum AutomationURL {
    static func command(for url: URL) -> MenuBarCommand? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme?.lowercased() == "tmenubar", components.user == nil, components.password == nil,
              components.port == nil, components.percentEncodedPath.isEmpty || components.percentEncodedPath == "/",
              components.percentEncodedQuery == nil, components.percentEncodedFragment == nil else { return nil }
        switch components.host?.lowercased() {
        case "toggle": return .toggleGroup
        case "show-all": return .showAll
        case "search": return .quickAccess
        default: return nil
        }
    }

    static func address(for command: MenuBarCommand) -> String {
        switch command {
        case .toggleGroup: "tmenubar://toggle"
        case .showAll: "tmenubar://show-all"
        case .quickAccess: "tmenubar://search"
        }
    }
}
