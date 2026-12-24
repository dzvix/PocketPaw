import AppKit

private final class FakeCamera: CameraInput {
    var permission: ((Bool) -> Void)?
    var output: ((Camera.Event) -> Void)?
    var finish: (() -> Void)?
    func authorize(_ resolve: @escaping (Bool) -> Void) { permission = resolve }
    func start(_ receive: @escaping (Camera.Event) -> Void) { output = receive }
    func stop(_ completion: @escaping () -> Void) { finish = completion }
}

func checkMonitorLifecycle() {
    let id = "test.pocketpaw.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: id)!
    defer { defaults.removePersistentDomain(forName: id) }
    let camera = FakeCamera()
    let model = Supervisor(defaults: defaults, camera: camera)
    model.muted = true
    model.fog = false
    precondition(camera.permission == nil)
    model.start()
    model.stop(.paused)
    camera.permission?(true)
    precondition(camera.output == nil && model.mode == .paused)
    model.start()
    camera.permission?(false)
    precondition(model.mode == .denied && camera.output == nil)
    model.start()
    camera.permission?(true)
    precondition(model.mode == .running)
    model.stop(.paused)
    guard model.mode != .paused, camera.finish != nil else {
        fputs("FAIL: reports camera off before capture queue finishes\n", stderr)
        exit(1)
    }
    model.preview()
    precondition(!model.previewing)
    camera.output?(.failed("stale"))
    camera.finish?()
    precondition(model.mode == .paused)
    model.preview()
    precondition(model.previewing && model.displaying)
    model.tick(ProcessInfo.processInfo.systemUptime + 5)
    precondition(!model.previewing && !model.displaying && model.stats.warnings == 0)
    model.start()
    camera.permission?(true)
    let base = ProcessInfo.processInfo.systemUptime
    let normal = Reading(width: 0.2, y: 0.52, roll: 0, pitch: nil)
    let close = Reading(width: 0.3, y: 0.52, roll: 0, pitch: nil)
    for i in 0...34 { camera.output?(.sample(i < 13 ? normal : close, base + Double(i)*0.2)) }
    precondition(model.posture.alert && model.displaying && model.stats.warnings == 1)
    camera.output?(.sample(normal, base + 7))
    precondition(!model.displaying && !model.posture.alert)
    for i in 36...54 { camera.output?(.sample(close, base + Double(i)*0.2)) }
    precondition(model.displaying && model.stats.warnings == 2)
    model.tick(base + 12)
    precondition(!model.displaying && !model.posture.available)
    model.tick(base + 19)
    camera.finish?()
    guard case .failed = model.mode else { preconditionFailure("No camera timeout") }
    print("Authorization, pending stop, stale callbacks, preview, alerts, lost tracking and timeout passed")
}

import Vision

func checkVisionFixture(_ path: String) throws {
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
          let zoom = image.cropping(to: CGRect(x: 60, y: 38, width: 384, height: 384))
    else { throw CheckFailure("Expected 512px astronaut fixture") }
    let request = VNDetectFaceRectanglesRequest()
    func read(_ frame: CGImage) throws -> Reading {
        guard let value = try Camera.measure(VNImageRequestHandler(cgImage: frame), request: request)
        else { throw CheckFailure("Vision did not find a face") }
        return value
    }
    let seated = try read(image)
    let forward = try read(zoom)
    print("Vision sample widths", seated.width, forward.width, "roll", seated.roll, "pitch", seated.pitch as Any)
    var posture = Posture()
    for i in 0...33 {
        posture.accept(i < 13 ? seated : forward, at: Double(i) / 5, delay: 3, sensitivity: 1)
    }
    guard posture.issue == .near && posture.alert else { throw CheckFailure("Expected distance reminder") }
}
