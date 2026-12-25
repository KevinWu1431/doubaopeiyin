import Foundation

struct Problem: LocalizedError {
    var message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

struct Script: Codable, Equatable {
    var text: String
    var speaker: String
    var rate: Int
    var volume: Int
    var style: String
    var format: String
    var subtitle: Bool

    func validate() throws {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, text.unicodeScalars.count <= 3000 else {
            throw Problem("请输入文稿，每次最多 3,000 字。")
        }
        guard speaker.range(of: #"^[a-zA-Z0-9_\-]{1,120}$"#, options:.regularExpression) != nil,
              (-50...100).contains(rate), (-50...100).contains(volume), style.count <= 160,
              ["mp3","wav"].contains(format) else { throw Problem("请检查音色、语气和音频参数。") }
    }
    func request(key: String) throws -> URLRequest {
        try validate()
        guard !key.isEmpty, key.utf8.count <= 1024, key.utf8.allSatisfy({(33...126).contains($0)}) else {
            throw Problem("请在 API 设置里填写 Agent Plan 专属 API Key。")
        }
        let url = URL(string: "https://openspeech.bytedance.com/api/v3/plan/tts/unidirectional")!
        var request = URLRequest(url: url, cachePolicy:.reloadIgnoringLocalCacheData, timeoutInterval: 90)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField:"Content-Type")
        request.setValue(key, forHTTPHeaderField:"X-Api-Key")
        request.setValue("seed-tts-2.0", forHTTPHeaderField:"X-Api-Resource-Id")
        request.setValue(UUID().uuidString, forHTTPHeaderField:"X-Api-Request-Id")
        request.setValue("*", forHTTPHeaderField:"X-Control-Require-Usage-Tokens-Return")
        var audio: [String:Any] = ["format": format == "mp3" ? "mp3":"pcm", "sample_rate":24000,
                                    "speech_rate":rate, "loudness_rate":volume]
        if subtitle { audio["enable_subtitle"] = true }
        var params: [String:Any] = ["text":text, "speaker":speaker, "audio_params":audio]
        if !style.isEmpty {
            let additions = try JSONSerialization.data(withJSONObject:["context_texts":[style]])
            params["additions"] = String(decoding:additions, as:UTF8.self)
        }
        request.httpBody = try JSONSerialization.data(withJSONObject:["req_params":params])
        return request
    }
}

struct Clip {
    var audio: Data
    var srt: String
}

struct ResponseStream {
    private var pending = Data()
    private var sound = Data()
    private var total = 0
    private var captions: [(Double,Double,String)] = []
    private(set) var finished = false

    mutating func feed(_ bytes:Data) throws {
        total += bytes.count
        guard total <= 128 * 1024 * 1024 else { throw Problem("音频过大，请分段合成。") }
        pending.append(bytes)
        while let end = pending.firstIndex(of:10) {
            let line = pending[..<end]
            pending.removeSubrange(...end)
            try read(line)
        }
    }

    private mutating func read(_ data:Data) throws {
        if finished || data.isEmpty { return }
        var line = String(decoding:data, as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines)
        if line.isEmpty || line.hasPrefix("event:") || line.hasPrefix(":") { return }
        if line.hasPrefix("data:") { line = String(line.dropFirst(5)) }
        guard let obj = (try? JSONSerialization.jsonObject(with:Data(line.utf8))) as? [String:Any] else {
            throw Problem("服务返回的数据格式异常，请检查网络或代理。")
        }
        let code = (obj["code"] as? NSNumber)?.intValue ?? Int(obj["code"] as? String ?? "0") ?? -1
        if code == 20000000 { finished = true; return }
        if code != 0 {
            let msg = (obj["message"] as? String ?? "").lowercased()
            let hint:String
            if code == 40402003 { hint = "超过服务的单次文本长度限制，请分段生成。" }
            else if msg.contains("concurrency") { hint = "并发请求过多，请稍后再试。" }
            else if msg.contains("speaker") { hint = "音色不可用或未获授权，请换一个音色。" }
            else if msg.contains("quota") { hint = "请在方舟控制台检查套餐额度。" }
            else if msg.contains("auth") || msg.contains("api key") { hint = "请检查 Agent Plan 专属 API Key 及套餐状态。" }
            else { hint = "合成失败，请检查文稿、音色和套餐权限。" }
            throw Problem("\(hint)（错误码 \(code)）")
        }
        if let raw = obj["data"] as? String, !raw.isEmpty {
            guard let part = Data(base64Encoded:raw) else { throw Problem("音频分片损坏，请检查网络。") }
            sound.append(part)
            if sound.count > 64 * 1024 * 1024 { throw Problem("音频超过 64 MB，请分段生成。") }
        }
        if let sentence = (obj["sentence"] ?? obj["subtitle"]) as? [String:Any],
           let words = sentence["words"] as? [[String:Any]],
           let start = (words.first?["startTime"] as? NSNumber)?.doubleValue,
           let end = (words.last?["endTime"] as? NSNumber)?.doubleValue, start >= 0, end > start, end < 86400 {
            let raw = (sentence["text"] as? String) ?? words.compactMap{$0["word"] as? String}.joined()
            let text = raw.split(whereSeparator:{$0.isNewline}).joined(separator:" ").trimmingCharacters(in:.whitespaces)
            if !text.isEmpty && !captions.contains(where:{$0.0 == start && $0.1 == end && $0.2 == text}) {
                captions.append((start,end,text))
            }
        }
    }

    mutating func finish(wav:Bool) throws -> Clip {
        if !pending.isEmpty { try read(pending) }
        guard finished else { throw Problem("连接中断，没有收到合成完成标记，已舍弃不完整音频。") }
        guard !sound.isEmpty else { throw Problem("服务未返回音频，请检查文稿和音色。") }
        if wav {
            guard sound.count % 2 == 0 else { throw Problem("PCM 音频数据不完整。") }
            sound = Self.wavHeader(bytes:sound.count) + sound
        }
        let srt = captions.sorted{$0.0 < $1.0}.enumerated().map { i, line in
            "\(i+1)\n\(Self.stamp(line.0)) --> \(Self.stamp(line.1))\n\(line.2)\n"
        }.joined(separator:"\n")
        return Clip(audio:sound, srt:srt)
    }

    static func stamp(_ seconds:Double) -> String {
        let ms = Int((seconds * 1000).rounded())
        return String(format:"%02d:%02d:%02d,%03d", ms/3600000, ms/60000%60, ms/1000%60, ms%1000)
    }
    // 24 kHz, mono, little-endian signed 16-bit PCM. Only one header per file.
    static func wavHeader(bytes:Int) -> Data {
        var data = Data("RIFF".utf8)
        func put<T:FixedWidthInteger>(_ n:T) {
            withUnsafeBytes(of:n.littleEndian) { data.append(contentsOf:$0) }
        }
        put(UInt32(36+bytes)); data.append(Data("WAVEfmt ".utf8)); put(UInt32(16))
        put(UInt16(1)); put(UInt16(1)); put(UInt32(24000)); put(UInt32(48000))
        put(UInt16(2)); put(UInt16(16)); data.append(Data("data".utf8)); put(UInt32(bytes))
        return data
    }
}

// One serial delegate queue per request. Never follow a redirect carrying a key.
final class Synthesis: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private var stream = ResponseStream()
    private var failure: Error?
    private var logID = ""
    private var wav = false
    private var completion: ((Result<Clip,Error>) -> Void)?
    private var task: URLSessionDataTask?
    func run(_ script:Script, key:String, completion:@escaping (Result<Clip,Error>)->Void) throws {
        let request = try script.request(key:key)
        self.completion = completion
        wav = script.format == "wav"
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpShouldSetCookies = false
        config.timeoutIntervalForResource = 480
        let session = URLSession(configuration:config,delegate:self,delegateQueue:nil)
        let task = session.dataTask(with:request)
        self.task = task
        task.resume()
    }
    func cancel() { task?.cancel() }
    func urlSession(_ session:URLSession, task:URLSessionTask, willPerformHTTPRedirection response:HTTPURLResponse,
                    newRequest request:URLRequest, completionHandler:@escaping (URLRequest?) -> Void) { completionHandler(nil) }
    func urlSession(_ session:URLSession, dataTask:URLSessionDataTask, didReceive response:URLResponse,
                    completionHandler:@escaping (URLSession.ResponseDisposition)->Void) {
        guard let http = response as? HTTPURLResponse else {
            failure = Problem("无法识别服务响应。"); completionHandler(.cancel); return
        }
        if let log = http.value(forHTTPHeaderField:"X-Tt-Logid"),
           log.range(of:#"^[A-Za-z0-9-]{1,128}$"#, options:.regularExpression) != nil { logID = log }
        switch http.statusCode {
        case 200: completionHandler(.allow); return
        case 401,403: failure = Problem("认证或授权失败（HTTP \(http.statusCode)）。请核对专属 API Key、音色权限及套餐状态。")
        case 429: failure = Problem("请求受限（HTTP 429），请检查套餐余量或稍后再试。")
        case 400: failure = Problem("请求被拒绝（HTTP 400），请检查音色、文稿长度和参数。")
        default: failure = Problem("语音服务响应异常（HTTP \(http.statusCode)）。")
        }
        completionHandler(.cancel)
    }
    func urlSession(_ session:URLSession, dataTask:URLSessionDataTask, didReceive data:Data) {
        guard failure == nil else { return }
        do { try stream.feed(data) } catch { failure = error; dataTask.cancel() }
    }
    func urlSession(_ session:URLSession, task:URLSessionTask, didCompleteWithError error:Error?) {
        defer { session.finishTasksAndInvalidate() }
        let result:Result<Clip,Error>
        do {
            if let failure { throw failure }
            if let err = error as? URLError {
                if err.code == .cancelled { throw Problem("已停止接收。服务端可能已消耗额度。") }
                if err.code == .timedOut { throw Problem("请求超时，请检查网络或缩短文稿。") }
                throw Problem("无法连接豆包语音服务，请检查网络。\(err.localizedDescription)")
            } else if let error { throw error }
            result = .success(try stream.finish(wav:wav))
        } catch {
            let suffix = logID.isEmpty ? "" : "\nLog ID  \(logID)"
            result = .failure(Problem(error.localizedDescription + suffix))
        }
        let callback = completion
        completion = nil
        DispatchQueue.main.async { callback?(result) }
    }
}
