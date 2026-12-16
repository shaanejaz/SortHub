import Foundation
import Observation

@MainActor @Observable
final class AppSettings {
    var includeSubfolders: Bool {
        didSet {
            defaults.set(includeSubfolders, forKey: Key.includeSubfolders)
            if includeSubfolders != oldValue { subfoldersChanged?() }
        }
    }
    /// Lets a scan already on screen catch up.
    @ObservationIgnored var subfoldersChanged: (() -> Void)?
    /// The last arrangement used, kept for next time.
    var rule: ArrangeRule {
        didSet { defaults.set(try? JSONEncoder().encode(rule), forKey: Key.rule) }
    }

    @ObservationIgnored private let defaults: UserDefaults
    private enum Key {
        static let includeSubfolders = "includeSubfolders"
        static let rule = "arrangeRule"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        includeSubfolders = defaults.object(forKey: Key.includeSubfolders) as? Bool ?? true
        rule = defaults.data(forKey: Key.rule).flatMap { try? JSONDecoder().decode(ArrangeRule.self, from: $0) } ?? ArrangeRule()
    }
}
