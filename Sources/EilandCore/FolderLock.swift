import Foundation

/// Lets one copy of the app at a time use the folder with the plans and the socket.
/// macOS lets go of the lock by itself when the app stops, however it stops.
public enum FolderLock {
    /// False when another copy already uses this folder.
    public static func take(_ folder: URL) -> Bool {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        let fd = open(folder.appendingPathComponent("eiland.lock").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard fd >= 0 else { return true }
        if flock(fd, LOCK_EX | LOCK_NB) == 0 { return true }
        let busy = errno == EWOULDBLOCK
        close(fd)
        return !busy
    }
}
