import AppKit

/// TEMPORARY, to find out how pictures added to a step end up in steps of their own. Writes what happens to
/// steps and pictures to ~/Library/Logs/StepGuide/activity.log on this Mac. Steps and pictures are named
/// by the start of their IDs: no titles, text, file names or screenshots. Nothing is sent anywhere.
@MainActor
enum ActivityLog {
    /// Tests (run with a --option) keep theirs apart.
    static let url = CommandLine.arguments.contains { $0.hasPrefix("--") }
        ? FileManager.default.temporaryDirectory.appendingPathComponent("StepGuide-test-activity.log")
        : FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/StepGuide/activity.log")
    private static var file: FileHandle?
    private static var last: [ObjectIdentifier: [(step: String, images: [String])]] = [:]
    private static let time: DateFormatter = { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"; return f }()

    static func short(_ id: UUID?) -> String {
        guard let id else { return "none" }
        return id == EditorState.overviewID ? "overview" : String(id.uuidString.prefix(4))
    }

    static func write(_ s: String) {
        if file == nil {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            if !FileManager.default.fileExists(atPath: url.path) { FileManager.default.createFile(atPath: url.path, contents: nil) }
            file = try? FileHandle(forWritingTo: url)
            _ = try? file?.seekToEnd()
            let info = Bundle.main.infoDictionary
            write("=== StepGuide \(info?["CFBundleShortVersionString"] ?? "?") started")
            for (name, what) in [(Notification.Name.NSUndoManagerDidUndoChange, "UNDO"), (.NSUndoManagerDidRedoChange, "REDO")] {
                NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { _ in
                    MainActor.assumeIsolated { write(what) }
                }
            }
        }
        try? file?.write(contentsOf: Data("\(time.string(from: Date())) \(s)\n".utf8))
    }

    static func event(_ s: String, _ editor: EditorState) {
        write("[\(name(editor))] \(s) (selected \(short(editor.selectedStepID)))")
    }

    private static func name(_ editor: EditorState) -> String {
        String(UInt(bitPattern: ObjectIdentifier(editor).hashValue) % 10000)
    }

    /// Writes how the steps and their pictures differ from the last time, if they do.
    static func compare(_ editor: EditorState, _ when: String) {
        guard editor.document != nil else { return }
        let now = editor.doc.guide.steps.map { (step: String($0.id.uuidString.prefix(4)), images: $0.canvas.images.map { String($0.imageID.prefix(4)) }) }
        let key = ObjectIdentifier(editor), old = last[key] ?? []
        guard !now.elementsEqual(old, by: { $0 == $1 }) else { return }
        last[key] = now
        let before = Dictionary(old.map { ($0.step, $0.images) }, uniquingKeysWith: { a, _ in a })
        let after = Dictionary(now.map { ($0.step, $0.images) }, uniquingKeysWith: { a, _ in a })
        var changes: [String] = []
        for (i, s) in now.enumerated() {
            if let was = before[s.step] {
                if was != s.images { changes.append("step \(i + 1) \(s.step) pictures \(was) -> \(s.images)\(s.images.count < was.count ? " LOST" : "")") }
            } else { changes.append("new step \(i + 1) \(s.step) \(s.images)") }
        }
        for s in old where after[s.step] == nil { changes.append("step \(s.step) \(s.images) gone") }
        if changes.isEmpty { changes = ["steps reordered"] }
        event("\(when): \(changes.joined(separator: "; ")) | all: \(now.map { "\($0.step)\($0.images)" }.joined(separator: " "))", editor)
    }
}
