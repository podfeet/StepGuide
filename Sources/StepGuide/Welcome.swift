import AppKit
import SwiftUI

// MARK: - Welcome window

/// What StepGuide opens with, instead of the system's file window, until it's turned off.
struct WelcomeView: View {
    static let windowID = "welcome"
    static let showKey = "showWelcomeAtLaunch"
    static var showsAtLaunch: Bool {
        UserDefaults.standard.object(forKey: showKey) == nil || UserDefaults.standard.bool(forKey: showKey)
    }

    @AppStorage(WelcomeView.showKey) private var showAtLaunch = true
    @Environment(\.newDocument) private var newDocument
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 18) {
            VStack(spacing: 6) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable().frame(width: 88, height: 88)
                    .accessibilityHidden(true)
                Text("Welcome to StepGuide").font(.title.bold()).accessibilityAddTraits(.isHeader)
                Text("Turn screenshots into step-by-step guides.").foregroundStyle(.secondary)
            }
            VStack(spacing: 8) {
                choice("Take the Tour", "See how it works in a practice guide", "hand.point.up.left") { Tour.start(newDocument) }
                    .keyboardShortcut(.defaultAction)
                choice("New Guide", "Start with an empty guide", "plus") {
                    DispatchQueue.main.async { newDocument(GuideDocument()) }   // See Tour.openPracticeGuide.
                }
                choice("Open a Guide…", "Choose one you've saved", "folder") { NSDocumentController.shared.openDocument(nil) }
                choice("StepGuide Help", "Read how to do things", "questionmark.circle") { openWindow(id: "help") }
            }
            Toggle("Show this window when StepGuide opens", isOn: $showAtLaunch)
        }
        .padding(28)
        .frame(width: 400)
        .onEscape { dismiss() }
    }

    private func choice(_ title: String, _ detail: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.title2).frame(width: 30).foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.headline)
                    Text(detail).font(.callout).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .contentShape(Rectangle())
            .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityHint(detail)
    }

    /// Closes the welcome window once a guide is open.
    @MainActor static func close() {
        NSApp.windows.first { $0.isVisible && $0.identifier?.rawValue.hasPrefix(windowID) == true }?.close()
    }
}

// MARK: - Tour

/// The tour's stops, in order. Each is a bubble pointing at part of the practice guide's window.
/// The text says where that part is, for anyone who can't see what the bubble points to.
enum Tour: Int, CaseIterable {
    case capture, steps, tools, instructions, inspector, export

    var title: String {
        switch self {
        case .capture: "Capture"
        case .steps: "Your Steps"
        case .tools: "Annotation Tools"
        case .instructions: "Instructions"
        case .inspector: "Inspector"
        case .export: "Export"
        }
    }

    var text: String {
        switch self {
        case .capture:
            "The camera takes a screenshot and adds it as a new step. Click the arrow beside it for more ways to capture, such as after a delay. From any other app, press \(HotKey.current.display) instead.\n\nmacOS asks for Screen Recording permission the first time."
        case .steps:
            "The sidebar on the left lists the guide's steps, numbered for you. Drag them to change the order.\n\nAbove the steps is the guide itself, here called “Practice Guide”. Click it to give your guide a title and description."
        case .tools:
            "Choose a tool, then drag on the screenshot. Hover over each tool to learn the single letter key that chooses it, e.g. N for numbered counters."
        case .instructions:
            "Add any written instructions that will be displayed above (or below) the screenshot. You can also add numbered lists to correspond to any numbered counters you've added to the screenshot."
        case .inspector:
            "The panel on the right has the settings for whatever is selected: the step, a picture or an annotation. Select an arrow, for example, to change its color."
        case .export:
            "Preview your guide, then save it as a PDF, a web page or Markdown.\n\nThat's the tour. Play with this practice guide as much as you like, then choose File ▸ New to make your own."
        }
    }

    /// What VoiceOver reads, where the text shown relies on seeing or hovering.
    var spokenText: String {
        switch self {
        case .tools:
            "In the middle of the toolbar. Choose a tool, then drag on the screenshot. Each tool has a single letter key that chooses it, for example N for numbered counters. The Keyboard Shortcuts topic in StepGuide Help lists them all."
        case .instructions: "Under the step's title. " + text
        default: text
        }
    }

    var next: Tour? { Tour(rawValue: rawValue + 1) }
    var previous: Tour? { Tour(rawValue: rawValue - 1) }

    /// The first step of a practice guide that was just made, so its window knows to begin the tour.
    @MainActor static var pendingStepID: UUID?

    /// Opens a new practice guide and begins the tour in it.
    @MainActor static func start(_ newDocument: NewDocumentAction) {
        openPracticeGuide(newDocument, withTour: true)
    }

    /// Opens a new practice guide. Each one is a fresh, unsaved copy.
    @MainActor static func openPracticeGuide(_ newDocument: NewDocumentAction, withTour: Bool = false) {
        let practice = practiceGuide()
        pendingStepID = withTour ? practice.guide.steps.first?.id : nil
        // After the click is finished: a window made during it gets a squeezed toolbar.
        DispatchQueue.main.async { newDocument(practice) }
    }

    /// A small guide with everything the tour points to. Its picture is the one in the help.
    @MainActor static func practiceGuide() -> GuideDocument {
        var doc = GuideDocument()
        doc.guide.subject = "Practice Guide"
        doc.guide.summary = "A guide to try things out in. Change anything you like."

        var first = Step()
        first.title = "Choose your capture shortcut"
        first.text = "1. Turn on **Capture from any app with the shortcut**.\n2. Click the shortcut and press the keys you want."
        if let url = HelpLibrary.folder?.appendingPathComponent("images/settings.png"), let png = try? Data(contentsOf: url),
           let size = ImageStore.pointSize(of: png) {
            doc.images["practice"] = png
            first.altText = "StepGuide's Settings window, with the Capture section at the top."
            first.canvas.images = [PlacedImage(imageID: "practice", frame: CGRect(origin: .zero, size: size))]
            first.canvas.size = size
            func add(_ kind: AnnotationKind, _ start: CGPoint, _ end: CGPoint = .zero) {
                first.canvas.annotations.append(Annotation(kind: kind, start: start, end: end, style: .builtInDefault(for: kind)))
            }
            add(.counter, CGPoint(x: 275, y: 94))
            add(.counter, CGPoint(x: 140, y: 130))
            add(.arrow, CGPoint(x: 276, y: 198), CGPoint(x: 362, y: 134))
        }
        var second = Step()
        second.title = "Take a screenshot"
        second.text = "Go to any app and press your shortcut. Drag across the part of the screen you want, and it becomes a new step here."
        var third = Step()
        third.title = "Point things out"
        third.level = 1
        third.text = "Draw on the new screenshot with the tools in the toolbar."
        doc.guide.steps = [first, second, third]
        return doc
    }
}

extension EditorState {
    /// Shows a stop of the tour, first making sure the part of the window it points to is there.
    func showTour(_ stop: Tour?) {
        if stop != nil {
            if currentStep?.canvas.images.isEmpty ?? true {
                guard let pictured = doc.guide.steps.first(where: { !$0.canvas.images.isEmpty }) else { tour = nil; return }
                select(step: pictured.id)
            }
            showInspector = true
            if sidebar == .detailOnly { sidebar = .all }
        }
        guard tour != nil, stop != nil else { tour = stop; return }
        // A bubble can't open while another is still closing.
        tour = nil
        Task {
            try? await Task.sleep(for: .milliseconds(350))
            tour = stop
        }
    }
}

extension View {
    /// Runs an action for the Esc key, wherever the focus is in the window.
    func onEscape(_ action: @escaping () -> Void) -> some View {
        background {
            Button("Close", action: action).keyboardShortcut(.cancelAction)
                .opacity(0).allowsHitTesting(false).focusable(false).accessibilityHidden(true)
        }
    }

    /// Shows a stop's bubble pointing at this view while the tour is there.
    func tourStop(_ stop: Tour, _ editor: EditorState, edge: Edge, anchor: PopoverAttachmentAnchor = .rect(.bounds)) -> some View {
        modifier(TourStop(stop: stop, editor: editor, edge: edge, anchor: anchor))
    }
}

private struct TourStop: ViewModifier {
    let stop: Tour
    let editor: EditorState
    let edge: Edge
    let anchor: PopoverAttachmentAnchor

    func body(content: Content) -> some View {
        let shown = editor.tour == stop   // Read here, so the bubble follows the tour.
        content.popover(isPresented: Binding(
            get: { shown },
            // Moving to another stop also closes this bubble; only end the tour if it didn't move.
            set: { if !$0, editor.tour == stop { editor.tour = nil } }
        ), attachmentAnchor: anchor, arrowEdge: edge) {
            TourBubble(stop: stop, editor: editor)
        }
    }
}

struct TourBubble: View {
    let stop: Tour
    let editor: EditorState
    @AccessibilityFocusState private var headingFocused: Bool
    @State private var escMonitor: Any?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(stop.title).font(.headline)
                    .accessibilityLabel("\(stop.title). Tour, \(stop.rawValue + 1) of \(Tour.allCases.count)")
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($headingFocused)
                Spacer()
                Text("\(stop.rawValue + 1) of \(Tour.allCases.count)").font(.callout).foregroundStyle(.black.opacity(0.65))
                    .accessibilityHidden(true)
            }
            Text(stop.text).fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(stop.spokenText)
            HStack {
                if stop.next != nil {
                    Button("End Tour") { editor.showTour(nil) }
                }
                Spacer()
                if let previous = stop.previous { Button("Back") { editor.showTour(previous) } }
                if let next = stop.next {
                    Button("Next") { editor.showTour(next) }.keyboardShortcut(.defaultAction)
                } else {
                    Button("Done") { editor.showTour(nil) }.keyboardShortcut(.defaultAction)
                }
            }
            .padding(.top, 2)
        }
        .padding(16)
        .frame(width: 320)
        // Pale yellow, like a sticky note, with dark text in Dark Mode too.
        .foregroundStyle(.black)
        .environment(\.colorScheme, .light)
        .background(Color(red: 1, green: 0.97, blue: 0.76).padding(-40))   // Beyond the edges, to color the arrow.
        // Clicking elsewhere leaves the bubble open, so things can be tried along the way.
        .interactiveDismissDisabled()
        // Esc ends the tour whether the bubble or the guide's window has the focus.
        .onAppear {
            escMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [editor] event in
                guard event.keyCode == 53, editor.tour != nil else { return event }
                editor.showTour(nil)
                return nil
            }
        }
        .onDisappear {
            if let escMonitor { NSEvent.removeMonitor(escMonitor) }
            escMonitor = nil
        }
        .task {
            try? await Task.sleep(for: .milliseconds(400))
            headingFocused = true
        }
    }
}
