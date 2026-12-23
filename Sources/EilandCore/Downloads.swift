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

/// One file that is coming in, as far as the browser tells about it.
public struct Download: Equatable, Identifiable, Sendable {
    public var id: UUID
    /// nil when the browser has not settled on a name yet.
    public var name: String?
    public var file: URL?
    public var received: Int64
    /// nil when the server does not say how much there is to come.
    public var total: Int64?

    /// More than any disk can hold. An app that names the largest number there is does not know it either, and two of
    /// those together are too much to count.
    private static let most: Int64 = 1 << 53

    public init(id: UUID = UUID(), name: String?, file: URL? = nil, received: Int64, total: Int64?) {
        (self.id, self.name, self.file) = (id, name, file)
        (self.received, self.total) = (min(max(0, received), Self.most), total.flatMap { $0 > 0 && $0 < Self.most ? $0 : nil })
    }

    public var progress: Double? { total.map { min(1, Double(received) / Double($0)) } }
}

/// All of them together.
extension [Download] {
    public var received: Int64 { reduce(0) { $0 + $1.received } }
    /// Only when it is known of every one.
    public var total: Int64? { isEmpty || contains { $0.total == nil } ? nil : reduce(0) { $0 + ($1.total ?? 0) } }
    public var progress: Double? { total.map { Swift.min(1, Double(received) / Double($0)) } }
}
