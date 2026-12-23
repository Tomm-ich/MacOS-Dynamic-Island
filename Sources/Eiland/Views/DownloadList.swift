import EilandCore
import SwiftUI
import UniformTypeIdentifiers

extension Download {
    var shownName: String { name ?? "Download" }

    /// "2.1 GB of 3.4 GB", as Finder writes it.
    static func size(_ received: Int64, of total: Int64?) -> String? {
        func text(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
        guard let total else { return received > 0 ? text(received) : nil }
        return tr("\(text(received)) of \(text(total))", "\(text(received)) van \(text(total))")
    }

    static func percent(_ progress: Double) -> String { "\(Int((progress * 100).rounded()))%" }

    /// By the ending of its name, so nobody has to look at the file itself.
    var icon: NSImage { NSWorkspace.shared.icon(for: name.flatMap { UTType(filenameExtension: ($0 as NSString).pathExtension) } ?? .data) }
}

/// Every download apart, underneath what they are together.
struct DownloadList: View {
    var downloads: [Download]
    var show: (Download) -> Void

    private static let most = 5, row: CGFloat = 30, gap: CGFloat = 11, above: CGFloat = 17, note: CGFloat = 14

    /// What the page needs for it.
    static func height(_ count: Int) -> CGFloat {
        let shown = CGFloat(min(count, most))
        return above + shown * row + (shown - 1) * gap + (count > most ? gap + note : 0)
    }

    /// After the island made room for it, and gone before that room is.
    static let appears = Swap.fade(after: 0.06)

    var body: some View {
        // All bars are as long as each other.
        let widest = downloads.prefix(Self.most).compactMap { Download.size($0.received, of: $0.total) }.map { textWidth($0, Row.font) }.max() ?? 0
        VStack(spacing: Self.gap) {
            ForEach(downloads.prefix(Self.most)) { download in
                Row(download: download, sizeWidth: widest) { show(download) }.frame(height: Self.row).transition(Self.appears)
            }
            if downloads.count > Self.most {
                let more = downloads.count - Self.most
                Text(tr("\(more) more", "nog \(more)")).font(.system(size: 11, weight: .medium)).dimmed(0.63).frame(height: Self.note).transition(Self.appears)
            }
        }
        .padding(.top, Self.above)
        .padding(.horizontal, 26)
    }

    private struct Row: View {
        var download: Download
        var sizeWidth: CGFloat
        var action: () -> Void

        static let font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)

        var body: some View {
            let size = Download.size(download.received, of: download.total)
            Button(action: action) {
                HStack(spacing: 10) {
                    Image(nsImage: download.icon).resizable().interpolation(.high).frame(width: 28, height: 28)
                    VStack(spacing: 2) {
                        HStack(spacing: 10) {
                            Text(download.shownName).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).lineLimit(1).truncationMode(.middle)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            if let progress = download.progress {
                                Text(Download.percent(progress)).font(.system(size: 13, weight: .medium)).monospacedDigit().foregroundStyle(.blue).fixedSize()
                            }
                        }
                        HStack(spacing: 10) {
                            if let progress = download.progress {
                                Bar(fraction: progress, color: .blue).frame(height: 4)
                            }
                            Text(size ?? tr("Waiting", "Wacht")).font(Font(Self.font as CTFont)).dimmed(0.63).lineLimit(1)
                                .frame(width: download.progress == nil ? nil : sizeWidth, alignment: .trailing)
                            if download.progress == nil { Spacer(minLength: 0) }
                        }
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(tr("Show in Finder", "Toon in Finder"))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel([download.shownName, download.progress.map(Download.percent) ?? size ?? tr("Waiting", "Wacht")].filter { !$0.isEmpty }.joined(separator: ", "))
            .accessibilityAddTraits(.isButton)
            .accessibilityHint(tr("Shows it in Finder", "Toont het in Finder"))
            .accessibilityAction(.default, action)
        }
    }
}
