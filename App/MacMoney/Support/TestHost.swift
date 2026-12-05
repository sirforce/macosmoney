import Foundation

/// True when the app was launched only to host the unit tests (`xcodebuild test`, ⌘U).
/// The app then opens an empty in-memory store and a placeholder window instead of the real data
/// file and ledger, and skips the automatic backup on quit. The tests make their own containers.
enum TestHost {
    static let isOn = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        || ProcessInfo.processInfo.environment["XCTestSessionIdentifier"] != nil
}
