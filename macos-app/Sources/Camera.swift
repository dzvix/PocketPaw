import AVFoundation
import Vision
import os

protocol CameraInput {
    func authorize(_ resolve: @escaping (Bool) -> Void)
    func start(_ receive: @escaping (Camera.Event) -> Void)
    func stop(_ completion: @escaping () -> Void)
}

// Access is requested only when Start is pressed. One serial queue owns the
// entire capture lifetime and runs inference. No preview frames leave the queue.
final class Camera: NSObject, CameraInput, AVCaptureVideoDataOutputSampleBufferDelegate {
    enum Event { case sample(Reading?, Double), failed(String) }
    private let queue = DispatchQueue(label: "com.pocketpaw.macos.vision", qos: .userInitiated)
    private var session: AVCaptureSession?
    private var handler: ((Event) -> Void)?
    private let generation = OSAllocatedUnfairLock(initialState: 0)
    private var last = -10.0
    private let request = VNDetectFaceRectanglesRequest()

    func authorize(_ resolve: @escaping (Bool) -> Void) {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: resolve(true)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async { resolve(granted) }
            }
        default: resolve(false)
        }
    }

    func start(_ receive: @escaping (Event) -> Void) {
        let ticket = generation.withLock { $0 }
        queue.async { [self] in
            guard generation.withLock({ $0 == ticket }) else { return }
            shutdown()
            handler = receive
            guard let device = AVCaptureDevice.default(for: .video) else {
                fail("找不到摄像头，连接后再试试。")
                return
            }
            let capture = AVCaptureSession()
            if capture.canSetSessionPreset(.vga640x480) { capture.sessionPreset = .vga640x480 }
            let output = AVCaptureVideoDataOutput()
            output.alwaysDiscardsLateVideoFrames = true
            guard let input = try? AVCaptureDeviceInput(device: device), capture.canAddInput(input) else {
                fail("相机暂时不可用，请检查权限或占用。")
                return
            }
            capture.addInput(input)
            guard capture.canAddOutput(output) else { fail("相机输出不可用，请重新连接。"); return }
            output.setSampleBufferDelegate(self, queue: queue)
            capture.addOutput(output)
            guard generation.withLock({ $0 == ticket }) else { return }
            session = capture
            capture.startRunning()
            if !capture.isRunning { fail("相机启动失败，请重新连接。") }
        }
    }

    func stop(_ completion: @escaping () -> Void) {
        generation.withLock { $0 &+= 1 }
        queue.async { [self] in
            shutdown()
            DispatchQueue.main.async { completion() }
        }
    }

    private func shutdown() {
        handler = nil
        session?.stopRunning()
        session = nil
        last = -10
    }

    private func emit(_ event: Event) {
        guard let handler else { return }
        DispatchQueue.main.async { handler(event) }
    }

    private func fail(_ message: String) {
        emit(.failed(message))
        shutdown()
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard session?.outputs.first === output else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - last >= 0.145, let pixel = CMSampleBufferGetImageBuffer(buffer) else { return }
        last = now
        do {
            let input = VNImageRequestHandler(cvPixelBuffer: pixel, orientation: .up)
            let reading = try Self.measure(input, request: request)
            emit(.sample(reading, now))
        } catch { fail("识别中断，请重新开启监工。") }
    }

    static func measure(_ input: VNImageRequestHandler, request: VNDetectFaceRectanglesRequest) throws -> Reading? {
        try input.perform([request])
        let faces = (request.results ?? []).filter { $0.confidence >= 0.6 && $0.boundingBox.width >= 0.075 }
        guard faces.count == 1, let face = faces.first,
              abs(face.yaw?.doubleValue ?? 0) < 0.70 else {
            return nil
        }
        let degrees = 180 / Double.pi
        return Reading(width: face.boundingBox.width, y: face.boundingBox.midY,
                       roll: (face.roll?.doubleValue ?? 0) * degrees,
                       pitch: face.pitch.map { $0.doubleValue * degrees })
    }
}
