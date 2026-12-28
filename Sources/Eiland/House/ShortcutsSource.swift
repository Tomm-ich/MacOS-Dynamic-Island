import EilandCore
import Foundation

/// The shortcuts in the folder for Eiland, each of them a tile. This is the way to Apple Home that Apple leaves open.
@MainActor
final class ShortcutsSource: HouseSource {
    var onHouse: (House) -> Void = { _ in }
    var onState: (HouseState) -> Void = { _ in }

    /// Runs the tool of macOS and gives what it says. Replaceable, because a test must never touch the user's shortcuts.
    private let tool: @Sendable ([String]) async -> (output: String, isFine: Bool)
    private var devices: [HouseDevice] = []
    private var isReading = false

    init(tool: @escaping @Sendable ([String]) async -> (output: String, isFine: Bool) = ShortcutsSource.shortcuts) { self.tool = tool }

    func start() {
        guard !isReading else { return }
        isReading = true
        if devices.isEmpty { onState(.connecting) }
        Task {
            await read()
            isReading = false
        }
    }

    func stop() {}

    private func read() async {
        let folders = await tool(["list", "--folders", "--show-identifiers"])
        guard folders.isFine else { return onState(.problem(.unreachable(tr("Shortcuts does not answer.", "Opdrachten antwoordt niet.")))) }
        guard let folder = HouseShortcuts.folder(in: folders.output) else { return forget(.noFolder) }
        let answer = await tool(["list", "--folder-name", folder.id, "--show-identifiers"])
        guard answer.isFine else { return onState(.problem(.unreachable(tr("Shortcuts does not answer.", "Opdrachten antwoordt niet.")))) }
        let known = Dictionary(devices.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        devices = HouseShortcuts.list(answer.output).map { item in
            var device = known[item.id] ?? HouseDevice(id: item.id, name: item.name, kind: .shortcut)
            device.name = item.name
            return device
        }
        guard !devices.isEmpty else { return forget(.emptyFolder) }
        onHouse(House(devices: devices))
        onState(.ready)
    }

    private func forget(_ why: HouseState.Problem) {
        devices = []
        onHouse(House())
        onState(.problem(why))
    }

    func send(_ order: HouseOrder, to device: String) async throws { try await run(device) }

    func run(_ id: String) async throws {
        let name = devices.first { $0.id == id }?.name ?? ""
        let answer = await tool(["run", id])
        guard answer.isFine else { throw HouseError(text: tr("“\(name)” did not work.", "“\(name)” is niet gelukt.")) }
        guard let place = devices.firstIndex(where: { $0.id == id }) else { return }
        switch HouseShortcuts.answer(answer.output) {
        case .on: (devices[place].power, devices[place].reading) = (true, nil)
        case .off: (devices[place].power, devices[place].reading) = (false, nil)
        case .text(let text): (devices[place].power, devices[place].reading) = (nil, HouseReading(.words, text))
        case .nothing: return
        }
        onHouse(House(devices: devices))
    }

    /// Everything it says goes to a file: for what a shortcut gives back there is no other way, and a file is never full.
    @Sendable nonisolated static func shortcuts(_ arguments: [String]) async -> (output: String, isFine: Bool) {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("eiland-" + UUID().uuidString + ".txt")
        FileManager.default.createFile(atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600])
        defer { try? FileManager.default.removeItem(at: file) }
        let process = Process(), isRun = arguments.first == "run"
        process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
        process.arguments = arguments + (isRun ? ["--output-path", file.path, "--output-type", "public.utf8-plain-text"] : [])
        // A shortcut must not wait for words that nobody types.
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = isRun ? FileHandle.nullDevice : (try? FileHandle(forWritingTo: file)) ?? FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        // It may take as long as it likes, for example because it asks something. So it must not keep a thread waiting.
        let isFine = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            process.terminationHandler = { continuation.resume(returning: $0.terminationStatus == 0) }
            do { try process.run() } catch {
                process.terminationHandler = nil
                continuation.resume(returning: false)
            }
        }
        return ((try? String(contentsOf: file, encoding: .utf8)) ?? "", isFine)
    }
}
