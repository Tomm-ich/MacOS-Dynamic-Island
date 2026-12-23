#if DEBUG
import AppKit
import EilandCore

/// Part 27 of the self test: several downloads at once, published as browsers do it, and the list of them.
extension SelfTest {
    func severalDownloads() async {
        let folder = Self.ownFolder!.appendingPathComponent("several", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        setenv("EILAND_DOWNLOADS", folder.path, 1)
        var shown: [String] = []
        model.reveal = { shown.append($0.lastPathComponent) }
        model.preferences.listsDownloads = false
        defer {
            model.preferences.listsDownloads = false
            UserDefaults.standard.removeObject(forKey: "listsDownloads")
        }
        model.downloads.start()

        /// - Parameter size: below zero when the server does not say.
        func publish(_ name: String, _ received: Double, of size: Int64) -> Progress {
            let progress = Progress(parent: nil, userInfo: [.fileOperationKindKey: Progress.FileOperationKind.downloading, .fileURLKey: folder.appendingPathComponent(name)])
            progress.kind = .file
            progress.totalUnitCount = size
            progress.completedUnitCount = Int64(received * Double(abs(size)))
            progress.publish()
            return progress
        }
        func finish(_ progress: Progress) { progress.completedUnitCount = progress.totalUnitCount; progress.unpublish() }
        func comes(_ what: String, _ happened: () -> Bool) async {
            for _ in 0..<150 where !happened() { await wait(0.02) }
            check(happened(), what)
        }
        let page = IslandModel.Page.activity(IslandModel.downloadsID)
        /// The middle of a row, and of the words above it.
        let list = row + 48 + 12 + 6 + 17, step: CGFloat = 41
        func onRow(_ index: Int) -> CGFloat { list + step * CGFloat(index) + 15 }

        let names = ["Holiday in Norway 2026 (all of the photos, full size).zip", "Big Buck Bunny.mp4", "Annual report.pdf", "Unconfirmed 866618.crdownload"]
        let parts: [(Double, Int64)] = [(0.62, 3_400_000_000), (0.08, 12_250_000_000), (0.97, 18_400_000), (0.4, 734_000_000)]
        var running = zip(names, parts).map { publish($0, $1.0, of: $1.1) }
        await comes("four downloads are one activity") { model.tasks[IslandModel.downloadsID]?.title == "4 downloads" }
        await comes("and it knows how far each of them is") { model.downloading.map { $0.progress.map { ($0 * 100).rounded() } } == [62, 8, 97, 40] }
        check(model.downloading.map(\.name) == [names[0], names[1], names[2], nil], "and what they are, as far as the browser says")
        model.expand(page)
        await look("downloads-together")
        let low = model.geometry.height

        await press(-70, row + 24)
        check(model.showsEachDownload && model.page == page && shown.isEmpty, "a click on the words folds it out")
        check(model.geometry.height == low + DownloadList.height(4), "the island makes room for four rows")
        await look("downloads-each")
        await press(-70, onRow(1))
        check(shown == [names[1]] && model.page == nil, "a click on a row shows that file: \(shown)")
        model.expand(page)
        await wait(0.8)
        check(model.showsEachDownload, "it is still folded out the next time")

        // One is done while someone looks at it.
        finish(running.remove(at: 2))
        await comes("what is done leaves the list") { model.downloading.count == 3 && model.geometry.height == low + DownloadList.height(3) }
        check(model.page == page, "and the page stays")
        await look("downloads-three")
        let endless = publish("Stream of a camera.bin", 0.5, of: -240_000_000)
        await comes("one without a known size") { model.downloading.last?.name == "Stream of a camera.bin" && model.downloading.last?.progress == nil && model.downloading.last?.received == 120_000_000 }
        check(model.tasks[IslandModel.downloadsID]?.progress == nil, "then nobody knows how far they are together")
        await look("downloads-unknown")
        endless.unpublish()

        for number in 1...5 { running.append(publish("Part \(number) of 5.rar", 0.15 * Double(number), of: 1_000_000_000)) }
        await comes("eight of them") { model.downloading.count == 8 }
        check(model.geometry.height == low + DownloadList.height(8) && DownloadList.height(8) == DownloadList.height(6), "five rows, and how many there are more")
        await look("downloads-many")
        shown = []
        await press(-70, row + 24)
        check(!model.showsEachDownload && model.geometry.height == low && model.page == page, "another click folds it in")
        await wait(0.6)
        await press(model.geometry.width / 2 - 20 - 23, row + 24)
        check(shown == [folder.lastPathComponent] && model.page == nil, "the arrow still opens the folder: \(shown)")

        // Down to one, which has nothing to fold out.
        model.preferences.listsDownloads = true
        while running.count > 1 { finish(running.removeLast()) }
        await comes("one is left") { model.downloading.count == 1 }
        model.alerts.forEach { model.dismiss($0.id) }
        model.expand(page)
        await look("downloads-one")
        check(!model.showsEachDownload && model.tasks[IslandModel.downloadsID]?.title == names[0], "one download shows by its name, as always")
        shown = []
        await press(-70, row + 24)
        check(shown == [names[0]], "and a click shows the file")
        running[0].cancel()
        running[0].unpublish()
        await comes("a cancelled one goes quietly") { model.tasks[IslandModel.downloadsID] == nil && model.alert == nil }
        model.downloads.stop()
    }
}
#endif
