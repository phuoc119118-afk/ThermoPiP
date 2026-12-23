import Foundation
import AVFoundation

/// Generates a tiny in-memory silent PCM WAV and keeps the playback audio session active
/// so iOS permits Picture-in-Picture to stay alive across apps without interrupting game/music audio.
final class SilentAudioKeeper {
    private var player: AVAudioPlayer?
    private(set) var isRunning = false

    func configureSession(mixWithOthers: Bool = true) {
        let session = AVAudioSession.sharedInstance()
        do {
            var options: AVAudioSession.CategoryOptions = []
            if mixWithOthers {
                options.insert(.mixWithOthers)
            }
            try session.setCategory(.playback, mode: .moviePlayback, options: options)
            try session.setActive(true)
        } catch {
            print("[SilentAudioKeeper] Audio session error: \(error.localizedDescription)")
        }
    }

    func start(mixWithOthers: Bool = true) {
        configureSession(mixWithOthers: mixWithOthers)
        if player == nil {
            let wavData = Self.makeSilentWAV(durationSeconds: 1.0, sampleRate: 8000)
            do {
                let p = try AVAudioPlayer(data: wavData, fileTypeHint: AVFileType.wav.rawValue)
                p.numberOfLoops = -1
                p.volume = 0.0
                p.prepareToPlay()
                player = p
            } catch {
                print("[SilentAudioKeeper] Failed to init AVAudioPlayer: \(error.localizedDescription)")
            }
        }
        player?.play()
        isRunning = player?.isPlaying ?? false
    }

    func stop() {
        player?.stop()
        isRunning = false
    }

    private static func makeSilentWAV(durationSeconds: Double, sampleRate: UInt32) -> Data {
        let numChannels: UInt16 = 1
        let bitsPerSample: UInt16 = 16
        let numSamples = UInt32(durationSeconds * Double(sampleRate))
        let byteRate = sampleRate * UInt32(numChannels) * UInt32(bitsPerSample / 8)
        let blockAlign = numChannels * (bitsPerSample / 8)
        let dataSize = numSamples * UInt32(blockAlign)
        let chunkSize = 36 + dataSize

        var data = Data()
        data.append("RIFF".data(using: .ascii)!)
        data.append(contentsOf: withUnsafeBytes(of: chunkSize.littleEndian) { Array($0) })
        data.append("WAVE".data(using: .ascii)!)
        data.append("fmt ".data(using: .ascii)!)
        data.append(contentsOf: withUnsafeBytes(of: UInt32(16).littleEndian) { Array($0) }) // Subchunk1Size
        data.append(contentsOf: withUnsafeBytes(of: UInt16(1).littleEndian) { Array($0) })  // AudioFormat PCM
        data.append(contentsOf: withUnsafeBytes(of: numChannels.littleEndian) { Array($0) })
        data.append(contentsOf: withUnsafeBytes(of: sampleRate.littleEndian) { Array($0) })
        data.append(contentsOf: withUnsafeBytes(of: byteRate.littleEndian) { Array($0) })
        data.append(contentsOf: withUnsafeBytes(of: blockAlign.littleEndian) { Array($0) })
        data.append(contentsOf: withUnsafeBytes(of: bitsPerSample.littleEndian) { Array($0) })
        data.append("data".data(using: .ascii)!)
        data.append(contentsOf: withUnsafeBytes(of: dataSize.littleEndian) { Array($0) })
        data.append(Data(count: Int(dataSize))) // All zeros = pure silence
        return data
    }
}
