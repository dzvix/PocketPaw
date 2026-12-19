import AVFoundation
import os

final class SoundEngine: @unchecked Sendable {
    enum Cue: CaseIterable { case hum, pop, crunch, bounce, squeak, key, chime, lamp }

    protocol Voice: AnyObject {
        func play() -> Bool
        func stop()
    }

    // Only the serial audio queue touches players or synthesized data. Never
    // hold the submission lock across a call into CoreAudio, even during stop.
    let queue = DispatchQueue(label: "com.pocketpaw.macos.audio")
    private let makePlayer: (Data) throws -> Voice
    private let generation = OSAllocatedUnfairLock(initialState: 0)
    private var players = [Voice]()
    private var sounds = [Cue: Data]()

    init(makePlayer: @escaping (Data) throws -> Voice = { try AVAudioPlayer(data: $0) }) {
        self.makePlayer = makePlayer
    }

    func stop() {
        generation.withLock { value in
            value &+= 1
            queue.async { [self] in
                players.forEach { $0.stop() }
                players.removeAll()
            }
        }
    }

    func play(_ cue: Cue, _ state: PetState) {
        guard !state.muted, !(state.muteTyping && cue == .key) else { return }
        let deadline = ContinuousClock.now + .milliseconds(500)
        generation.withLock { value in
            let ticket = value
            queue.async { [self] in
                // Drop pre-sleep work and stale typing bursts after a route stall.
                func current() -> Bool {
                    ContinuousClock.now < deadline && generation.withLock { $0 == ticket }
                }
                guard current() else { return }
                let data = sounds[cue] ?? synthesize(cue)
                sounds[cue] = data
                guard let player = try? makePlayer(data), current() else { return }
                if players.count == 5 { players.removeFirst().stop() }
                guard current(), player.play() else { return }
                players.append(player)
            }
        }
    }

    private func synthesize(_ cue: Cue) -> Data {
        // Start time, duration, initial and final frequency, gain, noise fraction.
        let notes: [(Double, Double, Double, Double, Double, Double)]
        switch cue {
        case .hum: notes = [(0, 0.38, 235, 330, 0.1, 0), (0.06, 0.31, 352, 495, 0.045, 0)]
        case .pop: notes = [(0, 0.11, 390, 990, 0.14, 0)]
        case .crunch: notes = [0.0, 0.12, 0.24].map { ($0, 0.075, 900, 130, 0.14, 0.78) }
        case .bounce: notes = [(0, 0.18, 690, 150, 0.12, 0), (0.09, 0.12, 165, 610, 0.09, 0)]
        case .squeak: notes = [(0, 0.23, 510, 1470, 0.11, 0.04), (0.18, 0.32, 1460, 340, 0.12, 0.04)]
        case .key: notes = [(0, 0.045, 480, 154, 0.09, 0.41), (0.026, 0.022, 1200, 640, 0.045, 0.6)]
        case .chime:
            notes = [(0, 0.7, 523, 523, 0.08, 0), (0.1, 0.65, 659, 659, 0.07, 0), (0.2, 0.7, 784, 784, 0.06, 0)]
        case .lamp: notes = [(0, 0.05, 780, 270, 0.09, 0.36), (0.07, 0.035, 420, 110, 0.08, 0.4)]
        }
        let rate = 44_100.0
        let length = Int(ceil(notes.map { $0.0 + $0.1 }.max()! * rate)) + 1
        var dst = [Float](repeating: 0, count: length)
        for (start, duration, f0, f1, gain, noise) in notes {
            for i in 0..<Int(duration * rate) {
                let t = Double(i) / rate
                let p = t / duration
                let wave = sin(2 * .pi * t * (f0 + 0.5 * (f1 - f0) * p))
                let sample = wave * (1 - noise) + noise * Double.random(in: -1...1)
                let env = min(1, t * 300) * (1 - p) * (1 - p)
                dst[Int(start * rate) + i] += Float(gain * env * sample)
            }
        }
        // RIFF/WAVE, mono signed 16-bit little-endian PCM.
        var wav = Data(capacity: 44 + length * 2)
        func write<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { wav.append(contentsOf: $0) }
        }
        wav.append(contentsOf: "RIFF".utf8)
        write(UInt32(36 + length * 2))
        wav.append(contentsOf: "WAVEfmt ".utf8)
        write(UInt32(16))
        write(UInt16(1))  // PCM
        write(UInt16(1))  // channels
        write(UInt32(rate))
        write(UInt32(rate * 2))
        write(UInt16(2))  // bytes per frame
        write(UInt16(16))
        wav.append(contentsOf: "data".utf8)
        write(UInt32(length * 2))
        for sample in dst {
            write(Int16(clamping: Int((sample * 32767).rounded())))
        }
        return wav
    }
}

extension AVAudioPlayer: SoundEngine.Voice {}
