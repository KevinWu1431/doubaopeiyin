import Foundation
import AVFoundation

enum CLI {
    static let help = """
    peiyin 1.0.1  ·  豆包配音 / Agent Plan
    peiyin "要朗读的文字" [-o 配音.mp3] [选项]
    peiyin -f 文稿.txt --voice 云舟 --speed 1.1 -o 旁白.wav --srt
    echo '你好，欢迎收听。' | peiyin - --style 温柔 --json
    peiyin "晚安，好梦。" --preset 深夜电台 -o 晚安.mp3
    peiyin presets [--json]    列出内置和自定义声音预设
    peiyin voices [--json]     列出音色及 ID
    peiyin status [--json]     检查本地密钥来源，不联网
    peiyin open                打开桌面应用，可在 API 设置中保存密钥

    -t, --text 文字           直接传入文稿，也可用位置参数
    -f, --file 路径           读取 UTF-8 文件，用 - 读取标准输入
    -o, --out 路径            按扩展名输出 .mp3 或 .wav，默认在当前目录新建 MP3
    --preset 名称             套用预设，单独设置的音色、语气、语速、音量优先
    -v, --voice 名称          内置音色名或 ID，默认 Vivi
    --speed 倍速              0.5 至 2，默认 1
    --volume 百分比           50 至 200 的整数，默认 100
    --style 语气              自然、温柔、欢快、沉稳或自定义语音指令
    --srt                     同时请求字幕，保存为同名 .srt 文件
    --dry-run                 只做本地检查，不读密钥、不联网、不生成文件
    --json                    结构化输出，便于 Codex 调用
    -h, --help                显示此帮助

    每次最多 3,000 字。请先在应用内勾选保存到钥匙串，或使用环境变量 PEIYIN_API_KEY。
    实际合成会消耗 Agent Plan 额度，开启超额后付费时可能产生费用。不会覆盖已有文件。
    """
    static func output(_ value:[String:Any]) {
        if let data = try? JSONSerialization.data(withJSONObject:value,options:[.sortedKeys,.withoutEscapingSlashes]){
            FileHandle.standardOutput.write(data+Data([10]))
        }
    }
    static func fail(_ error:Error, _ json:Bool) -> Never {
        if json { output(["ok":false,"error":error.localizedDescription]) }
        else { FileHandle.standardError.write(Data(("peiyin  "+error.localizedDescription+"\n").utf8)) }
        exit(1)
    }
    static func key() throws -> (String,String) {
        if let v = ProcessInfo.processInfo.environment["PEIYIN_API_KEY"]?.trimmingCharacters(in:.whitespacesAndNewlines), !v.isEmpty { return (v,"PEIYIN_API_KEY") }
        #if PREVIEW
        return ("offline","preview")
        #else
        let v = try Credentials.read()
        return (v, v.isEmpty ? "none":"keychain")
        #endif
    }
    static func main(_ raw:[String]) {
        let json = raw.contains("--json")
        do {
            var args = raw.filter{$0 != "--json"}
            if args.isEmpty || args.contains("-h") || args.contains("--help") || args == ["help"] { print(help); return }
            if args == ["--version"] {print("peiyin 1.0.1");return}
            if args == ["status"] {
                let (value,source) = try key()
                if json { output(["ok":true,"configured":!value.isEmpty,"source":source,"verified":false]) }
                else {print(value.isEmpty ? "尚未配置密钥。运行 peiyin open，在 API 设置中勾选保存到钥匙串。" : "已配置（\(source)），未向云端发起验证。")}
                return
            }
            guard let file = Bundle.main.resourceURL?.appendingPathComponent("Web/voices.json"),
                  let list = try? JSONDecoder().decode([[String:String]].self,from:Data(contentsOf:file)) else {
                throw Problem("音色库不可用，请检查应用资源。")
            }
            if args == ["presets"] {
                let items = try Library.local.presets()
                if json { output(["ok":true,"presets":items]) }
                else {
                    for item in items {
                        let name = item["name"] as? String ?? ""
                        let speaker = item["speaker"] as? String ?? ""
                        let voice = list.first(where:{$0["id"] == speaker})?["name"] ?? speaker
                        print([name,voice,item["style"] as? String ?? ""].joined(separator:"\t"))
                    }
                }
                return
            }
            if args == ["voices"] {
                if json {output(["ok":true,"voices":list])}
                else {for v in list { print(["name","gender","kind","id"].compactMap{v[$0]}.joined(separator:"\t")) }}
                return
            }
            if args.first == "speak" { args.removeFirst() }
            var pos=0, text:String?, path:String?, out:String?, voice="Vivi", speed=1.0, volume=100
            var style="", srt=false, dry=false, presetName:String?, overridden=Set<String>()
            func next() throws -> String {
                guard pos < args.count else {throw Problem("参数缺少值，请查看 peiyin --help。")}
                defer {pos += 1}
                return args[pos]
            }
            func chooseInput(_ value:String, isPath:Bool) throws {
                guard text == nil, path == nil else { throw Problem("一次只可使用一段文案、一个文件或标准输入。") }
                if isPath { path=value } else { text=value }
            }
            while pos < args.count {
                let opt = try next()
                switch opt {
                case "-t","--text": try chooseInput(next(),isPath:false)
                case "-f","--file": try chooseInput(next(),isPath:true)
                case "-o","--out","--output": out = try next()
                case "--preset": presetName = try next()
                case "-v","--voice": voice = try next(); overridden.insert("voice")
                case "--speed": speed = Double(try next()) ?? 0; overridden.insert("speed")
                case "--volume": volume = Int(try next()) ?? 0; overridden.insert("volume")
                case "--style": style = try next(); overridden.insert("style")
                case "--dry-run": dry = true
                case "--srt": srt = true
                case "-": try chooseInput("-",isPath:true)
                default:
                    guard !opt.hasPrefix("-") else {throw Problem("未知参数，请查看 peiyin --help。")}
                    try chooseInput(opt,isPath:false)
                }
            }
            if let name=presetName {
                let library = try Library.local.custom() + Preset.defaults
                guard let preset=library.first(where:{$0.name==name}) else {
                    throw Problem("未找到预设，请运行 peiyin presets。")
                }
                if !overridden.contains("voice") {voice=preset.speaker}
                if !overridden.contains("style") {style=preset.style}
                if !overridden.contains("speed") {speed=1+Double(preset.rate)/100}
                if !overridden.contains("volume") {volume=100+preset.volume}
            }
            guard (0.5...2.0).contains(speed), (50...200).contains(volume) else {
                throw Problem("语速范围为 0.5 至 2，音量范围为 50 至 200。")
            }
            guard let v=list.first(where:{$0["name"]?.lowercased() == voice.lowercased() || $0["id"]==voice}), let speaker=v["id"] else {
                throw Problem("没有此音色。运行 peiyin voices 查看可选音色。")
            }
            if let path {
                let f:FileHandle
                if path == "-" { f = .standardInput }
                else { f = try FileHandle(forReadingFrom:URL(fileURLWithPath:(path as NSString).expandingTildeInPath)) }
                defer { if path != "-" { try? f.close() } }
                var bytes = Data()
                while let piece = try f.read(upToCount:16384), !piece.isEmpty {
                    bytes += piece
                    if bytes.count>16384 {throw Problem("输入过长，请分段合成。")}
                }
                guard let input=String(data:bytes,encoding:.utf8) else {throw Problem("请使用 UTF-8 编码的文本文件。")}
                text=input
            }
            let presets=["自然":"","温柔":"请用轻柔、亲切的语气朗读，像在和朋友轻声聊天。",
                         "欢快":"请用明亮欢快的语气朗读，带一点笑意。","沉稳":"请用平静、沉稳的语气朗读，重点清晰，停顿自然。"]
            let filename = out ?? "peiyin-\(UUID().uuidString.prefix(8)).mp3"
            let url = URL(fileURLWithPath:(filename as NSString).expandingTildeInPath).standardizedFileURL
            let ext = url.pathExtension.lowercased()
            let captions=url.deletingPathExtension().appendingPathExtension("srt")
            guard ["mp3","wav"].contains(ext) else {throw Problem("输出文件名请以 .mp3 或 .wav 结尾。")}
            let script=Script(text:(text ?? "").trimmingCharacters(in:.whitespacesAndNewlines),speaker:speaker,
                              rate:Int(((speed-1)*100).rounded()),volume:volume-100,style:(!overridden.contains("style") && presetName != nil) ? style : (presets[style] ?? style),format:ext,subtitle:srt)
            try script.validate()
            let fm=FileManager.default
            guard !fm.fileExists(atPath:url.path), !srt || !fm.fileExists(atPath:captions.path) else {
                throw Problem("输出文件已存在，请改用其他文件名。")
            }
            let parent=url.deletingLastPathComponent().path
            var isDirectory:ObjCBool=false
            guard fm.fileExists(atPath:parent,isDirectory:&isDirectory),isDirectory.boolValue,fm.isWritableFile(atPath:parent) else {
                throw Problem("输出目录不存在或不可写。")
            }
            if dry {
                let request = try script.request(key:"preview")
                let payload = try JSONSerialization.jsonObject(with:request.httpBody!)
                output(["ok":true,"dry_run":true,"url":request.url!.absoluteString,"resource":"seed-tts-2.0","body":payload,"output":url.path])
                return
            }
            let (secret,_) = try key()
            guard !secret.isEmpty else {throw Problem("尚未配置专属密钥。运行 peiyin open，在 API 设置中勾选保存到钥匙串。")}
            func finish(_ result:Result<Clip,Error>) -> Never {
                do {
                    let clip = try result.get()
                    let player = try AVAudioPlayer(data:clip.audio)
                    guard player.duration>0 else { throw Problem("没有可解码的音频。") }
                    var info:[String:Any]=["ok":true,"output":url.path,"duration":player.duration,"bytes":clip.audio.count,"voice":v["name"] ?? voice]
                    var warning=""
                    var target=url
                    do {try clip.audio.write(to:url,options:.withoutOverwriting)}
                    catch {
                        target=fm.temporaryDirectory.appendingPathComponent("peiyin-"+UUID().uuidString+"."+ext)
                        try clip.audio.write(to:target,options:.withoutOverwriting)
                        info["output"]=target.path
                        warning="原路径保存失败，音频已暂存，请尽快另存。"
                    }
                    if srt {
                        if clip.srt.isEmpty {warning+="未收到有效字幕时间戳。"}
                        else {
                            do {
                                let dest=target.deletingPathExtension().appendingPathExtension("srt")
                                try Data(clip.srt.utf8).write(to:dest,options:.withoutOverwriting)
                                info["srt"]=dest.path
                            } catch {warning+="字幕保存失败。"}
                        }
                    }
                    if !warning.isEmpty {info["warning"]=warning}
                    if json {output(info)}
                    else {
                        print(target.path)
                        if let dest = info["srt"] as? String {print(dest)}
                        if !warning.isEmpty {print(warning)}
                    }
                    exit(0)
                } catch {fail(error,json)}
            }
            #if PREVIEW
            let test=URL(fileURLWithPath:ProcessInfo.processInfo.environment["TEST_DATA"]!).appendingPathComponent(ext+".jsonl")
            var stream=ResponseStream()
            try stream.feed(Data(contentsOf:test))
            finish(.success(try stream.finish(wav:ext == "wav")))
            #else
            let job=Synthesis()
            try job.run(script,key:secret) {finish($0)}
            dispatchMain()
            #endif
        } catch {fail(error,json)}
    }
}
