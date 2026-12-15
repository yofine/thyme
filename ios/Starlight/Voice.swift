#if os(iOS)
  import AVFoundation
  import SwiftUI

  /// Only the selected message or the user's finished recording goes to Token Plan.
  struct TokenPlanAudio {
    private let key: String
    private static let endpoint = "https://token-plan.cn-beijing.maas.aliyuncs.com/api/v1/services/"

    init?(_ provider: ProviderConfig) {
      guard provider.isBailian, provider.baseUrl == ProviderConfig.bailian.baseUrl,
        provider.apiKey.hasPrefix("sk-sp-"), provider.apiKey.count > 6
      else { return nil }
      key = provider.apiKey
    }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
      func urlSession(
        _ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
      ) { completionHandler(nil) }
    }

    private func post(_ path: String, _ body: [String: Any], session: URLSession) async throws
      -> Data
    {
      var request = URLRequest(url: URL(string: Self.endpoint + path)!, timeoutInterval: 90)
      request.httpMethod = "POST"
      request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
      request.httpBody = try JSONSerialization.data(withJSONObject: body)
      let (data, response) = try await session.data(for: request, delegate: NoRedirect())
      switch (response as? HTTPURLResponse)?.statusCode {
      case 200: return data
      case 401, 403: throw APIError.message("请检查百炼 Token Plan 密钥和语音模型权限。")
      case 429: throw APIError.message("百炼请求已达上限，请稍后再试。")
      default: throw APIError.message("语音服务暂时不可用，请稍后再试。")
      }
    }

    func transcribe(wav: Data, session: URLSession) async throws -> String {
      let content: [String: Any] = [
        "type": "input_audio",
        "input_audio": ["data": "data:audio/wav;base64," + wav.base64EncodedString()],
      ]
      let result = try await post(
        "aigc/multimodal-generation/generation",
        [
          "model": "qwen-audio-3.0-asr-flash",
          "input": ["messages": [["role": "user", "content": [content]]]],
          "parameters": ["format": "wav", "sample_rate": 16000],
        ], session: session)
      struct Response: Decodable {
        struct Output: Decodable { let text: String? }
        let output: Output
      }
      let text =
        try JSONDecoder().decode(Response.self, from: result).output.text?
        .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      guard !text.isEmpty else { throw APIError.message("没有听清，请再说一次。") }
      return text
    }

    func synthesize(_ text: String, session: URLSession) async throws -> Data {
      let result = try await post(
        "audio/tts/SpeechSynthesizer",
        [
          "model": "qwen-audio-3.0-tts-plus",
          "input": [
            "text": text, "voice": "longanhuan_v3.6", "format": "mp3", "sample_rate": 22050,
          ],
        ], session: session)
      struct Response: Decodable {
        struct Output: Decodable {
          struct Audio: Decodable { let url: URL }
          let audio: Audio
        }
        let output: Output
      }
      var url = try JSONDecoder().decode(Response.self, from: result).output.audio.url
      // Beijing Token Plan can sign an HTTP OSS link. Keep the signed path and query intact.
      if url.scheme == "http", url.host == "dashscope-result-bj.oss-cn-beijing.aliyuncs.com",
        url.port == nil, var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
      {
        components.scheme = "https"
        if let secure = components.url { url = secure }
      }
      guard url.scheme == "https", url.host != nil, url.user == nil, url.password == nil
      else { throw APIError.message("语音地址无效。") }
      // The signed media URL must not receive the Token Plan authorization header.
      let (audio, response) = try await session.data(from: url, delegate: NoRedirect())
      guard (response as? HTTPURLResponse)?.statusCode == 200, !audio.isEmpty
      else { throw APIError.message("无法下载语音，请重新朗读。") }
      return audio
    }

    static func passages(_ text: String) -> [String] {
      var rest = text[...]
      var parts: [String] = []
      while !rest.isEmpty {
        let limit = parts.isEmpty ? 48 : 128
        let prefix = rest.prefix(limit)
        var end = prefix.endIndex
        if end != rest.endIndex,
          let split = prefix.suffix(limit * 3 / 4).lastIndex(where: { "。！？.!?，,\n".contains($0) })
        {
          end = rest.index(after: split)
        }
        let part = rest[..<end].trimmingCharacters(in: .whitespacesAndNewlines)
        if !part.isEmpty { parts.append(part) }
        rest = rest[end...]
      }
      return parts
    }
  }

  @MainActor
  final class ChatVoice: NSObject, ObservableObject, AVAudioRecorderDelegate, AVAudioPlayerDelegate, AVSpeechSynthesizerDelegate
  {
    enum Phase: Equatable {
      case idle, requesting
      case listening(Date)
      case transcribing
      case loading(UUID)
      case playing(UUID)
    }
    @Published private(set) var phase = Phase.idle
    @Published var error: String?
    private var work: Task<Void, Never>?
    private var speechDownload: URLSession?
    private var recorder: AVAudioRecorder?
    private var player: AVAudioPlayer?
    private var recordingURL: URL?
    private var onFinish: (() -> Void)?
    private var playback: CheckedContinuation<Bool, Never>?
    private let speech = AVSpeechSynthesizer()
    private var utterance: AVSpeechUtterance?
    private var playbackTimeout: Task<Void, Never>?
    private var activated = false
    private let session = URLSession(configuration: .ephemeral)

    var speaking: UUID? {
      switch phase {
      case .loading(let id), .playing(let id): return id
      default: return nil
      }
    }
    var dictating: Bool { phase != .idle && speaking == nil }

    private func activate(_ category: AVAudioSession.Category) throws {
      let device = AVAudioSession.sharedInstance()
      try device.setCategory(category, mode: .default)
      try device.setActive(true)
      activated = true
    }

    private func deactivate() {
      if activated {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        activated = false
      }
    }

    func cancel() {
      speechDownload?.invalidateAndCancel()
      speechDownload = nil
      work?.cancel()
      work = nil
      onFinish = nil
      recorder?.delegate = nil
      recorder?.stop()
      recorder = nil
      if let recordingURL { try? FileManager.default.removeItem(at: recordingURL) }
      recordingURL = nil
      utterance = nil
      if speech.isSpeaking { speech.stopSpeaking(at: .immediate) }
      player?.delegate = nil
      player?.stop()
      player = nil
      finishPlayback(false)
      deactivate()
      phase = .idle
    }

    private func fail(_ message: String) {
      cancel()
      error = message
    }

    func record(using client: TokenPlanAudio, append: @escaping (String) -> Void) {
      cancel()
      phase = .requesting
      work = Task {
        let granted = await AVAudioApplication.requestRecordPermission()
        guard !Task.isCancelled else { return }
        guard granted else { return fail("请在系统设置中允许 thyme 使用麦克风。") }
        do {
          try activate(.record)
          let url = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString + ".wav")
          recordingURL = url
          let input = try AVAudioRecorder(
            url: url,
            settings: [
              AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16000,
              AVNumberOfChannelsKey: 1,
              AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
              AVLinearPCMIsBigEndianKey: false,
            ])
          recorder = input
          input.delegate = self
          guard input.record(forDuration: 299) else { return fail("无法开始录音，请检查麦克风。") }
          phase = .listening(Date())
          onFinish = { [weak self] in
            self?.transcribe(url, using: client, append: append)
          }
        } catch { fail("无法开始录音，请检查麦克风。") }
      }
    }

    func finishRecording() {
      guard let recorder, let onFinish else { return }
      self.onFinish = nil
      recorder.delegate = nil
      recorder.stop()
      self.recorder = nil
      deactivate()
      onFinish()
    }

    nonisolated func audioRecorderDidFinishRecording(
      _ recorder: AVAudioRecorder, successfully flag: Bool
    ) {
      Task { @MainActor in
        guard self.recorder === recorder else { return }
        if flag { self.finishRecording() } else { self.fail("录音中断，请重试。") }
      }
    }

    nonisolated func audioRecorderEncodeErrorDidOccur(_ recorder: AVAudioRecorder, error: Error?) {
      Task { @MainActor in
        if self.recorder === recorder { self.fail("录音中断，请重试。") }
      }
    }

    private func transcribe(
      _ url: URL, using client: TokenPlanAudio, append: @escaping (String) -> Void
    ) {
      phase = .transcribing
      work = Task {
        do {
          try Task.checkCancellation()
          let data = try Data(contentsOf: url)
          try FileManager.default.removeItem(at: url)
          recordingURL = nil
          guard data.count > 6400 else { return fail("录音太短，请再说一次。") }
          let text = try await client.transcribe(wav: data, session: session)
          try Task.checkCancellation()
          append(text)
          cancel()
        } catch {
          if !Task.isCancelled { fail((error as? APIError)?.localizedDescription ?? "语音识别失败，请重试。") }
        }
      }
    }

    func read(_ message: ChatMessage, using client: TokenPlanAudio?) {
      cancel()
      let parts = TokenPlanAudio.passages(message.text)
      guard !parts.isEmpty else { return }
      phase = .loading(message.id)
      work = Task {
        let start = Date()
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForResource = 10
        guard !Task.isCancelled else { return }
        let download = URLSession(configuration: config)
        speechDownload = download
        var next: Task<Data, Error>?
        defer { next?.cancel(); download.invalidateAndCancel() }
        func fetch(_ index: Int) -> Task<Data, Error>? {
          guard let client, index < parts.count else { return nil }
          return Task { try await client.synthesize(parts[index], session: download) }
        }
        next = fetch(0)
        do {
          for (index, part) in parts.enumerated() {
            try Task.checkCancellation()
            phase = .loading(message.id)
            var audio: AVAudioPlayer?
            if let request = next {
              do {
                let data = try await request.value
                try Task.checkCancellation()
                audio = try AVAudioPlayer(data: data)
                next = fetch(index + 1)
              } catch {
                try Task.checkCancellation()
                DeviceLog.shared.failure("朗读 · 在线合成", error)
                next = nil
              }
            }
            try Task.checkCancellation()
            if !activated { try activate(.playback) }
            if index == 0 {
              DeviceLog.shared.elapsed(audio == nil ? "朗读 · 系统语音" : "朗读 · 首段就绪", start)
            }
            phase = .playing(message.id)
            let success = await withCheckedContinuation { continuation in
              playback = continuation
              let duration = audio?.duration ?? Double(part.count) * 0.6
              playbackTimeout = Task {
                do { try await Task.sleep(for: .seconds(duration + 5)) } catch { return }
                finishPlayback(false)
              }
              if let audio {
                player = audio
                audio.delegate = self
                if !audio.play() { finishPlayback(false) }
              } else {
                player = nil
                let line = AVSpeechUtterance(string: part)
                line.voice = AVSpeechSynthesisVoice(language: part.contains { $0.isASCII == false } ? "zh-CN" : "en-US")
                utterance = line
                speech.delegate = self
                speech.speak(line)
              }
            }
            try Task.checkCancellation()
            guard success else {
              DeviceLog.shared.add("朗读 · 播放中断")
              return fail("无法播放语音，请重试。")
            }
          }
          DeviceLog.shared.elapsed("朗读 · 播放完成", start)
          cancel()
        } catch {
          if !Task.isCancelled {
            DeviceLog.shared.failure("朗读", error)
            fail("朗读失败，请重试。")
          }
        }
      }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish line: AVSpeechUtterance) {
      Task { @MainActor in
        if self.utterance === line { self.finishPlayback(true) }
      }
    }

    private func finishPlayback(_ success: Bool) {
      playbackTimeout?.cancel()
      playbackTimeout = nil
      playback?.resume(returning: success)
      playback = nil
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
      Task { @MainActor in
        if self.player === player { self.finishPlayback(flag) }
      }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
      Task { @MainActor in
        if self.player === player { self.finishPlayback(false) }
      }
    }
  }
#endif
