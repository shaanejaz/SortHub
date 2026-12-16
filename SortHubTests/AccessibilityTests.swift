import AppKit
import SwiftUI
import Testing
@testable import SortHub

extension WindowTests {
@MainActor
struct AccessibilityTests {
    /// Every control on every screen must say what it is.
    @Test func everyControlHasALabel() async throws {
        // SwiftUI only describes itself once something like VoiceOver is on.
        _ = NSApp.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: true as NSNumber, with: "AXEnhancedUserInterface")
        defer { _ = NSApp.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: false as NSNumber, with: "AXEnhancedUserInterface") }
        let folder = try TestFolder()
        for name in ["a.jpg", "b.jpg", "Old/c.pdf", "d.txt"] { try folder.file(name) }
        let defaults = try #require(UserDefaults(suiteName: "SortHubTests-ax"))
        defaults.removePersistentDomain(forName: "SortHubTests-ax")
        let model = OrganizeViewModel(folders: FolderAccess(defaults: defaults), settings: AppSettings(defaults: defaults), history: folder.historyModel(defaults), scanner: folder.scanner, pace: .none)

        func audit(_ screen: String, _ section: AppSection = .organize, expecting labels: [String]) async throws {
            let host = NSHostingView(rootView: RootView(section: .constant(section)).environment(model).environment(model.settings).environment(model.history))
            let window = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: 1120, height: 740), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            window.orderBack(nil)
            defer { window.close() }
            try await Task.sleep(for: .milliseconds(900))
            var controls: [(role: NSAccessibility.Role, label: String)] = []
            collect(host, into: &controls, depth: 0)
            let unnamed = controls.filter { $0.label.trimmingCharacters(in: .whitespaces).isEmpty }
            #expect(unnamed.isEmpty, "\(screen): \(unnamed.map(\.role.rawValue))")
            for label in labels {
                #expect(controls.contains { $0.label.localizedCaseInsensitiveContains(label) }, "\(screen) is missing “\(label)” in \(controls.map(\.label))")
            }
            print("AX \(screen): \(controls.count) controls")
        }
        func wait(_ phase: OrganizeViewModel.Phase) async throws {
            for _ in 0..<1000 where model.phase != phase { try await Task.sleep(for: .milliseconds(10)) }
            try #require(model.phase == phase)
        }

        try await audit("pick", expecting: ["Organize", "History", "Settings", "Choose Folder", "Downloads", "Desktop", "Documents"])
        model.open(folder.root)
        try await wait(.review)
        try await audit("review", expecting: ["Back to Start", "Scan Again", "Change Folder", "By Type", "By Date", "By Size", "Images, 2 files", "Include Images", "Organize"])
        model.open(try #require(model.plan?.groups.first))
        try await audit("files", expecting: ["Back to Folders", "Sort by Name", "Deselect All", "Include a.jpg"])
        try await audit("settings", .settings, expecting: ["Include subfolders", "Medium starts at", "Use Standard Sizes"])
        try await audit("support", .support, expecting: ["Support", "Message on LinkedIn", "Report a problem", "Check for updates"])
        model.closeGroup()
        model.organize()
        try await wait(.done)
        try await audit("done", expecting: ["Home", "Undo", "Show in Finder", "Sort Another Folder", "Move to Trash"])
        try await audit("history", .history, expecting: ["Undo"])
    }

    private static let controlRoles: Set<NSAccessibility.Role> = [.button, .checkBox, .popUpButton, .menuButton, .textField, .radioButton, .link, .slider]

    /// SwiftUI's elements answer the accessibility calls without declaring the
    /// protocol, so they are asked by name.
    private func ask(_ object: NSObject, _ question: String) -> Any? {
        let selector = NSSelectorFromString(question)
        return object.responds(to: selector) ? object.perform(selector)?.takeUnretainedValue() : nil
    }

    private func collect(_ element: Any, into controls: inout [(role: NSAccessibility.Role, label: String)], depth: Int) {
        guard depth < 60, let element = element as? NSObject else { return }
        if let role = (ask(element, "accessibilityRole") as? String).map(NSAccessibility.Role.init(rawValue:)), Self.controlRoles.contains(role) {
            let titleElement = ask(element, "accessibilityTitleUIElement") as? NSObject
            let names = [ask(element, "accessibilityLabel"), ask(element, "accessibilityTitle"), titleElement.flatMap { ask($0, "accessibilityValue") }]
            controls.append((role, names.compactMap { $0 as? String }.joined(separator: " ")))
        }
        // Tables list their rows separately, made of ordinary views.
        let rows = (element as? NSTableView).map { table in (0..<table.numberOfRows).compactMap { table.rowView(atRow: $0, makeIfNecessary: false) }.flatMap(\.subviews).flatMap(\.subviews) } ?? []
        for button in rows.compactMap({ $0 as? NSButton }) { controls.append((.checkBox, button.accessibilityLabel() ?? "")) }
        for child in ask(element, "accessibilityChildren") as? [Any] ?? [] { collect(child, into: &controls, depth: depth + 1) }
    }

    @Test func supportLinksGoToTheRightPlaces() {
        #expect(SupportLink.linkedIn.absoluteString == "https://www.linkedin.com/in/shaanejaz")
        for link in [SupportLink.problems, SupportLink.updates] { #expect(link.absoluteString.hasPrefix("https://github.com/shaanejaz/SortHub/")) }
    }

    /// Reads the real menu bar: the promised shortcuts exist, and no two
    /// commands share one.
    @Test func menuShortcutsAreCompleteAndUnique() throws {
        var shortcuts: [String: [String]] = [:]
        func walk(_ menu: NSMenu) {
            menu.update()
            for item in menu.items {
                if let submenu = item.submenu { walk(submenu) }
                guard !item.keyEquivalent.isEmpty, !item.isAlternate, !item.isHidden else { continue }
                let modifiers = item.keyEquivalentModifierMask.intersection([.command, .shift, .option, .control]).rawValue
                shortcuts["\(modifiers)-\(item.keyEquivalent)", default: []].append(item.title)
            }
        }
        walk(try #require(NSApp.mainMenu))
        let command = NSEvent.ModifierFlags.command.rawValue
        for (key, title) in [("o", "Choose Folder…"), ("z", "Undo Last Organization"), ("\r", "Organize Files"), ("r", "Scan Again"), ("[", "Back"), (",", "Settings…"), ("1", "Organize"), ("2", "History"), ("?", "SortHub Support")] {
            #expect(shortcuts["\(command)-\(key)"] == [title], "⌘\(key)")
        }
        let shared = shortcuts.filter { $0.value.count > 1 }
        #expect(shared.isEmpty, "\(shared)")
    }
}
}
