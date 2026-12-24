import AppKit

let args = CommandLine.arguments
do {
    guard let resources = Bundle.main.resourceURL else { throw CocoaError(.fileReadNoSuchFile) }
    if let index = args.firstIndex(of: "--qa-render") {
        guard index + 1 < args.count else {
            fputs("Usage: PocketPaw --qa-render <dir>\n", stderr)
            exit(64)
        }
        _ = NSApplication.shared
        try renderQA(
            PetStageView(resources: resources), into: URL(fileURLWithPath: args[index + 1], isDirectory: true))
        try MainActor.assumeIsolated {
            try renderMonitorQA(into: URL(fileURLWithPath: args[index + 1], isDirectory: true))
        }
    } else {
        let app = NSApplication.shared
        let delegate = try AppDelegate(stage: PetStageView(resources: resources))
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
} catch {
    fputs("PocketPaw: \(error)\n", stderr)
    exit(1)
}
