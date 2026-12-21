import Foundation

/// The app speaks Dutch on a Mac set to Dutch, and English everywhere else.
/// `EILAND_LANGUAGE=en` or `nl` overrides that, for tests and screenshots.
public let speaksDutch: Bool = {
    let language = ProcessInfo.processInfo.environment["EILAND_LANGUAGE"] ?? Locale.preferredLanguages.first ?? "en"
    return language.lowercased().hasPrefix("nl")
}()

/// Both languages side by side, so that nobody changes the one and forgets the other.
public func tr(_ english: String, _ dutch: String) -> String { speaksDutch ? dutch : english }
