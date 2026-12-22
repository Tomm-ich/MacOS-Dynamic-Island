import EilandCore
import Foundation

let usage = tr("""
eiland: put your own Live Activity in the island.

  eiland run [options] <command>      follow a command until it is done
  eiland start <name> [options]       begin an activity, now or later
  eiland update <name> [options]      change it
  eiland stop <name> [--done | --failed]
  eiland timer <duration>             for example 25 (minutes), 90s, 5:00 or 1h15
  eiland timer stop
  eiland demo

Options:
  --title <text>       --text <text>       second line
  --progress <0-100>   or 'unknown'
  --value <text>       beside the notch, for example "2-1"; at most \(Command.maxValue) characters
  --until <time>       counts down to 18:40 or "2026-12-22 18:40"
  --at <time>          starts then, for example at 20:45
  --alert              opens the island for a few seconds
  --icon <SF Symbol>   for example hammer.fill
  --color <name>       green, orange, red, yellow, purple, pink, white or cyan

An empty text ("") takes --text, --value or --until away again.
The same works as a link, for Shortcuts and Siri: eiland://start?name=pizza&until=18:40
""", """
eiland: zet je eigen Live Activity in het eiland.

  eiland run [opties] <opdracht>      volg een opdracht tot hij klaar is
  eiland start <naam> [opties]        begin een activiteit, nu of later
  eiland update <naam> [opties]       werk hem bij
  eiland stop <naam> [--klaar | --mislukt]
  eiland timer <duur>                 bijvoorbeeld 25 (minuten), 90s, 5:00 of 1u15
  eiland timer stop
  eiland demo

Opties:
  --titel <tekst>      --tekst <tekst>     tweede regel
  --voortgang <0-100>  of 'onbekend'
  --waarde <tekst>     naast de notch, bijvoorbeeld "2-1"; hoogstens \(Command.maxValue) tekens
  --tot <tijd>         telt af naar 18:40 of "2026-12-22 18:40"
  --om <tijd>          begint dan pas, bijvoorbeeld om 20:45
  --melding            klapt het eiland een paar tellen open
  --icoon <SF Symbol>  bijvoorbeeld hammer.fill
  --kleur <naam>       groen, oranje, rood, geel, paars, roze, wit of cyaan

Een lege tekst ("") haalt --tekst, --waarde of --tot weer weg.
Hetzelfde kan met een link, voor Opdrachten en Siri: eiland://start?naam=pizza&tot=18:40
""")

func fail(_ message: String, code: Int32 = 2) -> Never {
    FileHandle.standardError.write(Data("eiland: \(message)\n".utf8))
    exit(code)
}

final class Connection {
    private let fd: Int32

    init?() {
        guard var address = SocketPath.address(SocketPath.socket) else { return nil }
        fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        // Never let a stuck app hold up someone's build.
        var limit = timeval(tv_sec: 2, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
        // The child process must not inherit the connection, or it would outlive this command.
        _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard connected == 0 else { close(fd); return nil }
    }

    deinit { close(fd) }

    func send(_ command: Command) -> Reply {
        guard var data = try? JSONEncoder().encode(command) else { return Reply(ok: false, error: tr("Internal error", "Interne fout")) }
        data.append(0x0A)
        guard data.count <= LineBuffer.maxLine else { return Reply(ok: false, error: tr("This is too much text", "Dit is te veel tekst")) }
        guard data.withUnsafeBytes({ write(fd, $0.baseAddress, $0.count) }) == data.count else {
            return Reply(ok: false, error: tr("No connection to the app", "Geen verbinding met de app"))
        }
        var buffer = LineBuffer()
        var bytes = [UInt8](repeating: 0, count: 4096)
        while true {
            let count = read(fd, &bytes, bytes.count)
            guard count > 0, let lines = buffer.append(Data(bytes[0..<count])) else {
                return Reply(ok: false, error: tr("No answer from the app", "Geen antwoord van de app"))
            }
            if let line = lines.first {
                return (try? JSONDecoder().decode(Reply.self, from: line)) ?? Reply(ok: false, error: tr("Unreadable answer", "Onleesbaar antwoord"))
            }
        }
    }
}

/// Many are used to writing `--title=Pizza`, which here is the same as `--title Pizza`.
func unfolded(_ option: String) -> [String] {
    guard option.hasPrefix("--"), let equals = option.firstIndex(of: "=") else { return [option] }
    return [String(option[..<equals]), String(option[option.index(after: equals)...])]
}

/// Reads the options into the command and returns what is left.
func parse(_ arguments: ArraySlice<String>, into command: inout Command) -> [String] {
    var rest: [String] = [], options: [(name: String, value: String?)] = []
    var i = arguments.startIndex
    while i < arguments.endIndex {
        let parts = unfolded(arguments[i]), word = parts[0]
        i += 1
        guard word.hasPrefix("--") else { rest.append(word); continue }
        let name = String(word.dropFirst(2))
        if parts.count > 1 || Command.flags.contains(name) { options.append((name, parts.count > 1 ? parts[1] : nil)); continue }
        guard i < arguments.endIndex else { fail(tr("\(word) needs a value", "\(word) heeft een waarde nodig")) }
        options.append((name, arguments[i]))
        i += 1
    }
    do { try command.apply(options, dashes: "--") } catch { fail((error as? OptionError)?.message ?? "\(error)") }
    return rest
}

/// The app did it, but not entirely as asked.
func warn(_ reply: Reply) {
    if let remark = reply.error { FileHandle.standardError.write(Data("eiland: \(tr("note", "let op")): \(remark)\n".utf8)) }
}

func deliver(_ command: Command) -> Never {
    guard let connection = Connection() else { fail(tr("Eiland is not running. Open Eiland.app first.", "Eiland draait niet. Open eerst Eiland.app."), code: 1) }
    let reply = connection.send(command)
    if !reply.ok { fail(reply.error ?? tr("failed", "mislukt"), code: 1) }
    warn(reply)
    exit(0)
}

/// The app this command was typed in, so a click on the island brings it back.
let source = ProcessInfo.processInfo.environment["__CFBundleIdentifier"]

/// The title when none is given: the program and what it does, never the rest. Passwords and tokens
/// often stand on a command line, and the island is visible to everyone who looks along.
func title(for words: [String]) -> String {
    let program = (words[0] as NSString).lastPathComponent
    guard words.count > 1, let verb = words[1].first, verb.isLetter, words[1].count <= 20,
          words[1].allSatisfy({ $0.isLetter || $0.isNumber || "-_:.".contains($0) }) else { return program }
    return program + " " + words[1]
}

/// For the signal handlers, which can reach only a global.
private var child: pid_t = 0

func runCommand(_ arguments: ArraySlice<String>) -> Never {
    // Options come first; from the first other word on, or after --, it is the command itself.
    var i = arguments.startIndex
    while i < arguments.endIndex, arguments[i] != "--", arguments[i].hasPrefix("--") {
        let parts = unfolded(arguments[i])
        i += parts.count > 1 || Command.flags.contains(String(parts[0].dropFirst(2))) ? 1 : 2
    }
    let split = min(i, arguments.endIndex)
    let words = Array(arguments[split...].drop { $0 == "--" })
    guard !words.isEmpty else { fail(tr("usage: eiland run [options] -- <command>", "gebruik: eiland run [opties] -- <opdracht>")) }
    var command = Command(.start)
    _ = parse(arguments[..<split], into: &command)
    let id = "run-\(getpid())"
    command.id = id
    command.title = command.title ?? title(for: words)
    command.source = source
    command.attached = true
    if command.at != nil { fail(tr("--at works with 'start'. A command runs right away.", "--om werkt bij 'start'. Een opdracht loopt meteen.")) }
    // Without the app the command itself must still run.
    let connection = Connection()
    if let connection {
        warn(connection.send(command))
    } else {
        FileHandle.standardError.write(Data(tr("eiland: the app is not running, the command runs anyway\n", "eiland: de app draait niet, de opdracht loopt gewoon door\n").utf8))
    }

    // Ctrl-C reaches the child too. Outlive it, to report how it ended.
    signal(SIGINT, SIG_IGN)
    signal(SIGQUIT, SIG_IGN)
    var attributes: posix_spawnattr_t?
    posix_spawnattr_init(&attributes)
    var defaults = sigset_t()
    sigemptyset(&defaults)
    sigaddset(&defaults, SIGINT)
    sigaddset(&defaults, SIGQUIT)
    posix_spawnattr_setsigdefault(&attributes, &defaults)
    posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETSIGDEF))
    var argv = words.map { strdup($0) }
    argv.append(nil)
    let error = posix_spawnp(&child, words[0], nil, &attributes, argv, environ)
    var code: Int32 = error == ENOENT ? 127 : 126
    var killer: Int32 = 0
    if error != 0 {
        FileHandle.standardError.write(Data("eiland: \(words[0]): \(String(cString: strerror(error)))\n".utf8))
    } else {
        // Whoever stops this command means the work behind it.
        for number in [SIGTERM, SIGHUP] { signal(number) { if child > 0 { kill(child, $0) } } }
        var status: Int32 = 0
        while waitpid(child, &status, 0) == -1, errno == EINTR {}
        child = 0
        killer = status & 0x7F
        code = killer == 0 ? (status >> 8) & 0xFF : 128 + killer
    }
    var stop = Command(.stop)
    stop.id = id
    // Stopping something yourself is not a failure.
    if code != 128 + SIGINT { stop.outcome = code == 0 ? .success : .failure }
    _ = connection?.send(stop)
    if [SIGINT, SIGTERM, SIGHUP].contains(killer) {
        // End the same way, so that a loop around this command stops as well.
        signal(killer, SIG_DFL)
        kill(getpid(), killer)
    }
    exit(code)
}

let arguments = CommandLine.arguments.dropFirst()
guard let verb = arguments.first else { print(usage); exit(0) }
let rest = arguments.dropFirst()

switch verb {
case "run":
    runCommand(rest)
case "start", "update", "stop":
    var command = Command(verb == "start" ? .start : verb == "update" ? .update : .stop)
    let names = parse(rest, into: &command)
    guard names.count == 1 else { fail(tr("usage: eiland \(verb) <name> [options]", "gebruik: eiland \(verb) <naam> [opties]")) }
    command.id = names[0]
    if verb == "start" { command.source = source }
    deliver(command)
case "timer":
    guard rest.count == 1, let word = rest.first, let seconds = word == "stop" ? 0 : parseDuration(word) else {
        fail(tr("give a duration, for example 25, 90s or 1h15m, or 'stop'", "geef een duur, bijvoorbeeld 25, 90s of 1u15m, of 'stop'"))
    }
    var command = Command(.timer)
    command.seconds = seconds
    deliver(command)
case "demo":
    deliver(Command(.demo))
case "give-back-keys":
    // The app starts this itself, with its own number. Without one it helps at once, for whoever is in trouble.
    if let process = rest.first.flatMap({ pid_t($0) }) { Keyboards.giveBack(after: process) }
    Keyboards.turn([])
case "help", "--help", "-h":
    print(usage)
default:
    fail(tr("unknown command '\(verb)'. Try: eiland help", "onbekende opdracht '\(verb)'. Probeer: eiland help"))
}
