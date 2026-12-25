import Foundation

@MainActor
package enum SwipeTrace {
    #if DEBUG
    private static let output: FileHandle? = {
        guard let path = ProcessInfo.processInfo.environment["RIFFVELIO_SWIPE_TRACE"] else { return nil }
        FileManager.default.createFile(atPath: path, contents: nil)
        return FileHandle(forWritingAtPath: path)
    }()
    package static var enabled: Bool { output != nil }
    package static func record(_ message: @autoclosure () -> String) {
        guard let output else { return }
        let line = "\(ProcessInfo.processInfo.systemUptime) \(message())\n"
        try? output.write(contentsOf: Data(line.utf8))
    }
    #else
    package static var enabled: Bool { false }
    package static func record(_ message: @autoclosure () -> String) {}
    #endif
}
