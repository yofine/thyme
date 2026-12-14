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
        let prefix = rest.prefix(400)
        var end = prefix.endIndex
        if end != rest.endIndex,
          let split = prefix.suffix(240).lastIndex(where: { "。！？.!?\n".contains($0) })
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
  final class ChatVoice: NSObject, ObservableObject, AVAudioRecorderDelegate, AVAudioPlayerDelegate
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
    private var recorder: AVAudioRecorder?
    private var player: AVAudioPlayer?
    private var recordingURL: URL?
    private var onFinish: (() -> Void)?
    private var playback: CheckedContinuation<Bool, Never>?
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
      work?.cancel()
      work = nil
      onFinish = nil
      recorder?.delegate = nil
      recorder?.stop()
      recorder = nil
      if let recordingURL { try? FileManager.default.removeItem(at: recordingURL) }
      recordingURL = nil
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

    func read(_ message: ChatMessage, using client: TokenPlanAudio) {
      cancel()
      phase = .loading(message.id)
      work = Task {
        do {
          for part in TokenPlanAudio.passages(message.text) {
            try Task.checkCancellation()
            phase = .loading(message.id)
            let data = try await client.synthesize(part, session: session)
            try Task.checkCancellation()
            if !activated { try activate(.playback) }
            let output = try AVAudioPlayer(data: data)
            player = output
            output.delegate = self
            phase = .playing(message.id)
            let success = await withCheckedContinuation { continuation in
              playback = continuation
              if !output.play() { finishPlayback(false) }
            }
            try Task.checkCancellation()
            guard success else { return fail("无法播放语音，请重试。") }
          }
          cancel()
        } catch {
          if !Task.isCancelled { fail((error as? APIError)?.localizedDescription ?? "朗读失败，请重试。") }
        }
      }
    }

    private func finishPlayback(_ success: Bool) {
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
