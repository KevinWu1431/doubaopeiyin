import Foundation
import AVFoundation
import Security

enum Credentials {
    static let query:[String:Any] = [
        kSecClass as String:kSecClassGenericPassword,
        kSecAttrService as String:"local.shengjian.voice.AgentPlan",
        kSecAttrAccount as String:"Doubao TTS"
    ]
    static func read() throws -> String {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item:CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary,&item)
        if status == errSecItemNotFound { return "" }
        guard status == errSecSuccess, let data = item as? Data, let key = String(data:data,encoding:.utf8) else {
            throw Problem("未能读取钥匙串，可重新输入密钥。")
        }
        return key
    }
    static func change(_ key:String) throws {
        var status:OSStatus
        if key.isEmpty {
            status = SecItemDelete(query as CFDictionary)
            if status == errSecItemNotFound { return }
        } else {
            let value = [kSecValueData as String:Data(key.utf8)]
            status = SecItemUpdate(query as CFDictionary,value as CFDictionary)
            if status == errSecItemNotFound {
                status = SecItemAdd(query.merging(value){_,b in b} as CFDictionary,nil)
            }
        }
        guard status == errSecSuccess else { throw Problem("钥匙串操作未完成。请检查系统权限后再试。") }
    }
}

struct Record:Codable {
    let id:UUID
    let date:Double
    let script:Script
    let seconds:Double
    let hasSrt:Bool
    var dict:[String:Any] { (try? JSONSerialization.jsonObject(with:JSONEncoder().encode(self)) as? [String:Any]) ?? [:] }
}

struct Library {
    let root:URL
    let fm = FileManager.default
    func folder(_ id:UUID) -> URL { root.appendingPathComponent(id.uuidString,isDirectory:true) }
    func audioPath(_ item:Record) -> URL { folder(item.id).appendingPathComponent("voice."+item.script.format) }
    func all() -> [Record] {
        let paths = (try? fm.contentsOfDirectory(at:root, includingPropertiesForKeys:nil, options:.skipsHiddenFiles)) ?? []
        return paths.compactMap { path -> Record? in
            guard let id = UUID(uuidString:path.lastPathComponent),
                  let data = try? Data(contentsOf:path.appendingPathComponent("record.json")),
                  let item = try? JSONDecoder().decode(Record.self, from:data),
                  item.id == id, (try? item.script.validate()) != nil,
                  fm.fileExists(atPath:audioPath(item).path) else { return nil }
            return item
        }.sorted{$0.date > $1.date}
    }
    func save(_ item:Record, _ clip:Clip) throws {
        let dir = folder(item.id)
        try fm.createDirectory(at:dir,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        do {
            try clip.audio.write(to:audioPath(item),options:.atomic)
            if item.hasSrt { try Data(clip.srt.utf8).write(to:dir.appendingPathComponent("voice.srt"),options:.atomic) }
            try JSONEncoder().encode(item).write(to:dir.appendingPathComponent("record.json"),options:.atomic)
        } catch { try? fm.removeItem(at:dir); throw error }
    }
    func load(_ item:Record) throws -> Clip {
        let srt = (try? String(contentsOf:folder(item.id).appendingPathComponent("voice.srt"),encoding:.utf8)) ?? ""
        return try Clip(audio:Data(contentsOf:audioPath(item)), srt:srt)
    }
    func trash(_ item:Record) throws {
        try fm.trashItem(at:folder(item.id),resultingItemURL:nil)
    }
    static func waveform(_ url:URL) -> [Float] {
        guard let file = try? AVAudioFile(forReading:url), file.length > 0,
              let buf = AVAudioPCMBuffer(pcmFormat:file.processingFormat,frameCapacity:8192) else { return [] }
        var bars = [Float](repeating:0,count:200)
        var position = 0
        let n = Int(file.length)
        while position < n {
            do { try file.read(into:buf,frameCount:8192) } catch { break }
            guard let data = buf.floatChannelData, buf.frameLength > 0 else { break }
            for i in stride(from:0,to:Int(buf.frameLength),by:5) {
                let j = min((position+i)*bars.count/n,bars.count-1)
                bars[j] = max(bars[j],abs(data[0][i]))
            }
            position += Int(buf.frameLength)
        }
        let peak = max(bars.max() ?? 0, 0.001)
        return bars.map{sqrt($0/peak)}
    }
}

struct Preset:Codable {
    let name:String
    let speaker:String
    let style:String
    let rate:Int
    let volume:Int
    static let defaults = [
        Preset(name:"深夜电台",speaker:"zh_male_shenyeboke_uranus_bigtts",style:"像深夜电台主持人一样，声音温暖、低沉，贴近听众，句尾轻一些，停顿自然。",rate:-10,volume:0),
        Preset(name:"知性旁白",speaker:"zh_female_cancan_uranus_bigtts",style:"用知性温柔的女声讲述，吐字清晰，声音松弛，像在向朋友娓娓道来。",rate:-5,volume:0),
        Preset(name:"短视频解说",speaker:"zh_male_jieshuoxiaoming_uranus_bigtts",style:"用清亮、有活力的声音解说，开头有吸引力，重点词稍加重音，语句干脆。",rate:10,volume:0),
        Preset(name:"睡前故事",speaker:"zh_female_shaoergushi_uranus_bigtts",style:"用柔和、安静的声音讲睡前故事，带一点笑意，每句话之间留一点停顿。",rate:-15,volume:-5)
    ]
    func dictionary(builtin:Bool)->[String:Any] {
        ["name":name, "speaker":speaker, "style":style, "rate":rate, "volume":volume, "builtin":builtin]
    }
}
extension Library {
    static var local:Library {
        #if PREVIEW
        let dir=URL(fileURLWithPath:ProcessInfo.processInfo.environment["TEST_DATA"]!)
        #else
        let dir=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("Shengjian")
        #endif
        return Library(root:dir.appendingPathComponent("Takes"))
    }
    var settings:URL {root.deletingLastPathComponent().appendingPathComponent("presets.json")}
    func custom() throws -> [Preset] {
        guard fm.fileExists(atPath:settings.path) else {return []}
        return try JSONDecoder().decode([Preset].self,from:Data(contentsOf:settings))
    }
    func presets() throws -> [[String:Any]] {
        try custom().map{$0.dictionary(builtin:false)} + Preset.defaults.map{$0.dictionary(builtin:true)}
    }
    func changePreset(name:String, add:Preset?) throws {
        guard !name.isEmpty, name.count <= 24, !name.contains(where:{$0.isNewline}),
              !Preset.defaults.contains(where:{$0.name==name}) else {throw Problem("请为预设起一个新名字，最多 24 字。")}
        var items=try custom()
        if let add {
            guard !items.contains(where:{$0.name==name}) else {throw Problem("已有同名预设，请换个名字。")}
            guard add.style.count<=160,(-50...100).contains(add.rate),(-50...100).contains(add.volume) else {
                throw Problem("预设的语气或音量超出范围。")
            }
            items.insert(add,at:0)
        } else {
            items.removeAll{$0.name==name}
        }
        try fm.createDirectory(at:settings.deletingLastPathComponent(),withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        try JSONEncoder().encode(items).write(to:settings,options:.atomic)
    }
}
