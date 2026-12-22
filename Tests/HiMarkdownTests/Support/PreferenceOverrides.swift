import XCTest

extension XCTestCase {
    /// Gives a preference a value for the rest of this test, in this process only.
    /// A stored value would outlive a crashed test and change every later run.
    @MainActor
    func overridePreference(_ key: String, with value: Any) {
        let defaults = UserDefaults.standard
        let domain = UserDefaults.argumentDomain
        let previous = defaults.volatileDomain(forName: domain)[key]
        func install(_ value: Any?) {
            var values = defaults.volatileDomain(forName: domain)
            values[key] = value
            defaults.setVolatileDomain(values, forName: domain)
        }
        install(value)
        addTeardownBlock { @MainActor in install(previous) }
    }
}
