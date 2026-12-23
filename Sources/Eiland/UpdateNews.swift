import EilandCore
import Foundation

/// What Eiland has to tell about a version of itself.
enum UpdateNews: Equatable {
    /// An answer is on its way, with the version that runs now.
    case looking(String)
    case upToDate(String)
    case offline
    case failed
    /// Someone built this one, so there is nothing to put in its place.
    case ownBuild
    case installing(String)
    /// It is there, but right now something would get lost.
    case waiting(String)
    /// The same, and that something is Keep Awake. It can be on for days, so then it helps to know why.
    case awake(String)
    /// There is a new one, and the switch for doing it by itself is off.
    case available(String)
    /// Eiland cannot put it in place, so the user has to.
    case byHand(String)
    /// This is the new one.
    case done(String)

    /// Worth knowing for whoever was away. The rest is an answer to something that was just asked.
    var waits: Bool {
        switch self {
        case .available, .byHand, .done: true
        default: false
        }
    }

    var seconds: Double {
        switch self {
        // Until the answer or the new version takes its place.
        case .looking, .installing: 90
        case .available, .byHand, .done: 8
        case .upToDate, .offline, .failed, .ownBuild, .waiting, .awake: 5
        }
    }

    var face: AlertFace {
        let update = "arrow.down.circle.fill"
        switch self {
        case .looking(let mine):
            return AlertFace(symbol: "magnifyingglass", title: tr("Checking for Updates", "Zoekt naar updates"), detail: "Eiland " + mine)
        case .upToDate(let mine):
            return AlertFace(symbol: "sparkles", title: tr("Eiland Is Up to Date", "Eiland is helemaal bij"), detail: tr("Version \(mine)", "Versie \(mine)"), state: AlertFace.good)
        case .offline:
            return AlertFace(symbol: "wifi.exclamationmark", title: tr("No Internet", "Geen internet"), detail: tr("Cannot check for updates", "Kan niet naar updates zoeken"), state: AlertFace.careful(.orange))
        case .failed:
            return AlertFace(symbol: update, title: tr("Update Failed", "Bijwerken is niet gelukt"), detail: tr("Eiland tries again later", "Eiland probeert het later opnieuw"), state: AlertFace.careful(.orange))
        case .ownBuild:
            return AlertFace(symbol: "hammer.fill", title: tr("You Built This Eiland", "Je hebt dit Eiland zelf gebouwd"), detail: tr("So it does not update itself. Click for the latest release", "Het werkt zichzelf dus niet bij. Klik voor de nieuwste versie"), wraps: true)
        case .installing(let new):
            return AlertFace(symbol: update, color: .blue, title: "Eiland " + new, detail: tr("Installing…", "Wordt geïnstalleerd…"))
        case .waiting(let new):
            return AlertFace(symbol: update, color: .blue, title: "Eiland " + new, detail: tr("Installs at a quiet moment", "Komt op een rustig moment"),
                             state: .init(symbol: "clock", color: .blue))
        case .awake(let new):
            return AlertFace(symbol: update, color: .blue, title: "Eiland " + new, detail: tr("As soon as Keep Awake is off", "Zodra Wakker houden uit is"),
                             state: .init(symbol: "clock", color: .blue))
        case .available(let new):
            return AlertFace(symbol: update, color: .blue, title: "Eiland " + new, detail: tr("New version. Click to install it", "Nieuwe versie. Klik om te installeren"))
        case .byHand(let new):
            return AlertFace(symbol: update, color: .blue, title: "Eiland " + new, detail: tr("Eiland cannot install this one itself. Click to download it", "Eiland kan deze niet zelf installeren. Klik om te downloaden"), wraps: true)
        case .done(let new):
            return AlertFace(symbol: "sparkles", color: .yellow, title: "Eiland " + new, detail: tr("Updated. Click to see what's new", "Bijgewerkt. Klik om te zien wat er nieuw is"))
        }
    }
}
