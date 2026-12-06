import AVFoundation

final class PaperSound {
    enum Kind { case write, newline, erase, tear }
    static let shared = PaperSound()
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
    private init() {
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
    }
    func play(_ kind: Kind) {
        let duration: Double
        let frequency: Double
        switch kind {
        case .write: (duration, frequency) = (0.044, 4700)
        case .newline: (duration, frequency) = (0.092, 3200)
        case .erase: (duration, frequency) = (0.065, 2400)
        case .tear: (duration, frequency) = (0.32, 2100)
        }
        let count = AVAudioFrameCount(duration*format.sampleRate)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count),
              let samples = buffer.floatChannelData?[0] else { return }
        buffer.frameLength = count
        let center = frequency * Double.random(in: 0.88...1.12)
        let coefficient = 2*sin(.pi*center/format.sampleRate)
        var low = 0.0, band = 0.0
        for i in 0..<Int(count) {
            let t = Double(i)/Double(count)
            low += coefficient*band
            band += coefficient*(Double.random(in: -1...1)-low-0.85*band)
            let envelope = min(1, t*19)*pow(1-t, 1.7)
            let grain = kind == .tear ? 0.45 + 0.55*abs(sin(80*t+17*t*t)) : 1
            samples[i] = Float(0.08*band*envelope*grain)
        }
        if !engine.isRunning { do { try engine.start() } catch { return } }
        player.scheduleBuffer(buffer, at: nil, options: .interrupts)
        if !player.isPlaying { player.play() }
    }
}
