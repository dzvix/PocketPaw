import SwiftUI

@MainActor
func renderMonitorQA(into dir: URL) throws {
    let id = "qa.pocketpaw.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: id)!
    defer { defaults.removePersistentDomain(forName: id) }
    let model = Supervisor(defaults: defaults)
    func save<V: View>(_ view: V, _ name: String) throws {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.cgImage,
              let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: dir.appendingPathComponent(name + ".png"))
    }
    try save(Dashboard(model: model), "监工面板")
    try save(WarningView(issue: .near, demo: true, photo: nil, pause: {}), "提醒预览")
}
