import Foundation

/// The name a download will have, without what browsers add while it is still coming in.
/// nil when that is only a number, such as Chrome's "Unconfirmed 866618.crdownload".
public func downloadName(_ file: String) -> String? {
    let name = file as NSString
    guard ["crdownload", "part", "download", "opdownload", "partial"].contains(name.pathExtension.lowercased()) else { return file }
    let stem = name.deletingPathExtension
    if (stem as NSString).pathExtension.isEmpty, let number = stem.split(separator: " ").last,
       number.count >= 3, number.allSatisfy(\.isNumber) { return nil }
    return stem.isEmpty ? nil : stem
}
