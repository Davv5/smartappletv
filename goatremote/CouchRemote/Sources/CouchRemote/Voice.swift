import AVFoundation
import CouchRemoteCore
import Foundation
import OpusDecode
import Speech

enum VoiceSource: String {
    case remoteHID = "remote mic"
    case macMic = "Mac mic"
}

final class VoiceSession {
    var useMacMicFallback = false
    var onStatus: ((String) -> Void)?
    var onFinished: ((String, Intent, VoiceSource) -> Void)?

    private let interpreter = CommandInterpreter()
    private var opus: UnsafeMutableRawPointer?
    private var pcm: [Int16] = []
    private var reports = 0
    private var decodedFrames = 0
    private var startedAt: Date?
    private var listening = false
    private var engine: AVAudioEngine?

    func start() {
        guard !listening else { return }
        listening = true
        startedAt = Date()
        reports = 0
        decodedFrames = 0
        pcm = []
        if opus == nil { opus = CROpusCreate(48000) }
        onStatus?("Listening on remote mic…")
        Log.line("voice: start (remote HID)")
    }

    func ingest(_ report: Data) {
        guard listening else { return }
        reports += 1
        for packet in opusPackets(in: report) {
            var frame = [Int16](repeating: 0, count: 5760)
            let n = packet.withUnsafeBytes { raw -> Int32 in
                guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return CROpusDecode(opus, base, Int32(packet.count), &frame, Int32(frame.count))
            }
            if n > 0 {
                decodedFrames += 1
                pcm.append(contentsOf: frame.prefix(Int(n)))
            }
        }
    }

    func stop() {
        guard listening else { return }
        listening = false
        engine?.stop()
        engine = nil
        let elapsed = Date().timeIntervalSince(startedAt ?? Date())
        if elapsed < 0.25 {
            Log.line("voice: ignored tap (\(String(format: "%.2f", elapsed))s)")
            onStatus?("Tap ignored")
            return
        }
        Log.line("voice: stop reports=\(reports) opusFrames=\(decodedFrames) pcm=\(pcm.count)")
        if decodedFrames > 0, pcm.count > 1600 {
            finish(pcm48k: pcm, source: .remoteHID)
            return
        }
        if useMacMicFallback {
            onStatus?("No remote audio. Using Mac mic is already over — enable it before talking.")
            Log.line("voice: remote HID empty; fallback flag is on but Mac capture was not started with Siri")
            return
        }
        onStatus?("Remote mic sent no audio (\(reports) HID reports). See /tmp/couchremote.log")
    }

    /// Parallel Mac-mic capture for the same hold, used only when the menu toggle is on.
    func startMacMic() {
        guard useMacMicFallback else { return }
        do {
            let engine = AVAudioEngine()
            self.engine = engine
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
                self?.append(buffer)
            }
            try engine.start()
            Log.line("voice: Mac mic tap started")
        } catch {
            Log.line("voice: Mac mic failed \(error)")
        }
    }

    private func append(_ buffer: AVAudioPCMBuffer) {
        guard listening, let ch = buffer.floatChannelData?[0] else { return }
        let n = Int(buffer.frameLength)
        for i in 0..<n {
            let s = max(-1, min(1, ch[i]))
            pcm.append(Int16(s * Float(Int16.max)))
        }
        decodedFrames += n > 0 ? 1 : 0
    }

    private func finish(pcm48k: [Int16], source: VoiceSource) {
        onStatus?("Transcribing (\(source.rawValue))…")
        let pcm16 = downsample(pcm48k, from: 48000, to: 16000)
        let url = URL(fileURLWithPath: "/tmp/couchremote-last.wav")
        do {
            try writeWAV(pcm16, sampleRate: 16000, url: url)
        } catch {
            Log.line("voice: wav write failed \(error)")
            onStatus?("Could not write audio")
            return
        }
        Task {
            do {
                let text = try await self.transcribe(url: url)
                Log.line("voice: heard '\(text)'")
                let intent = self.interpreter.interpret(text)
                DispatchQueue.main.async {
                    self.onFinished?(text, intent, source)
                }
            } catch {
                Log.line("voice: speech failed \(error)")
                DispatchQueue.main.async {
                    self.onStatus?("Speech failed: \(error.localizedDescription)")
                }
            }
        }
    }

    private func transcribe(url: URL) async throws -> String {
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")), recognizer.isAvailable else {
            throw NSError(domain: "CouchRemote", code: 1, userInfo: [NSLocalizedDescriptionKey: "Speech recognizer unavailable"])
        }
        let request = SFSpeechURLRecognitionRequest(url: url)
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        return try await withCheckedThrowingContinuation { cont in
            var finished = false
            recognizer.recognitionTask(with: request) { result, error in
                guard !finished else { return }
                if let error {
                    finished = true
                    cont.resume(throwing: error)
                    return
                }
                if let result, result.isFinal {
                    finished = true
                    cont.resume(returning: result.bestTranscription.formattedString)
                }
            }
        }
    }
}

func opusPackets(in report: Data) -> [Data] {
    let bytes = [UInt8](report)
    guard bytes.count >= 6 else { return [] }
    var out: [Data] = []

    func take(_ start: Int, _ length: Int) {
        guard start >= 0, length > 1, start + length <= bytes.count else { return }
        let toc = bytes[start]
        if isLikelyOpusTOC(toc) {
            out.append(Data(bytes[start..<(start + length)]))
        }
    }

    if bytes[0] == 0xFA, bytes.count > 8 {
        let n = Int(bytes[min(5, bytes.count - 1)])
        if n > 2 && n < 90 { take(bytes.count >= n + 6 ? 6 : 1, n) }
        else { take(1, min(80, bytes.count - 1)) }
    }

    let offset = bytes.count == 101 ? 1 : 0
    if bytes.count >= 100 {
        let n = Int(bytes[offset + 4])
        if n > 2 && offset + 5 + n <= bytes.count {
            take(offset + 5, n)
        }
    }

    if bytes.count > 3, bytes[0] < 90, isLikelyOpusTOC(bytes[1]) {
        take(1, Int(bytes[0]))
    }

    if out.isEmpty, let idx = bytes.firstIndex(of: 0xB8) {
        take(idx, min(80, bytes.count - idx))
    }
    return out
}

private func isLikelyOpusTOC(_ toc: UInt8) -> Bool {
    toc == 0xB8 || toc == 0xB4 || toc == 0xBC || (toc & 0xF8) == 0xB8 || (toc & 0x80) != 0
}

private func downsample(_ input: [Int16], from: Int, to: Int) -> [Int16] {
    guard from > to else { return input }
    let step = Double(from) / Double(to)
    var out: [Int16] = []
    var i = 0.0
    while Int(i) < input.count {
        out.append(input[Int(i)])
        i += step
    }
    return out
}

private func writeWAV(_ samples: [Int16], sampleRate: Int, url: URL) throws {
    var data = Data()
    func u32(_ v: UInt32) { var x = v.littleEndian; withUnsafeBytes(of: &x) { data.append(contentsOf: $0) } }
    func u16(_ v: UInt16) { var x = v.littleEndian; withUnsafeBytes(of: &x) { data.append(contentsOf: $0) } }
    let dataSize = UInt32(samples.count * 2)
    data.append(contentsOf: Array("RIFF".utf8))
    u32(36 + dataSize)
    data.append(contentsOf: Array("WAVE".utf8))
    data.append(contentsOf: Array("fmt ".utf8))
    u32(16)
    u16(1)
    u16(1)
    u32(UInt32(sampleRate))
    u32(UInt32(sampleRate * 2))
    u16(2)
    u16(16)
    data.append(contentsOf: Array("data".utf8))
    u32(dataSize)
    for s in samples {
        u16(UInt16(bitPattern: s))
    }
    try data.write(to: url)
}
