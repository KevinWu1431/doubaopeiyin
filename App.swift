import Cocoa
import WebKit
import AVFoundation
import UniformTypeIdentifiers

@main
final class App: NSObject, NSApplicationDelegate, WKScriptMessageHandlerWithReply, WKNavigationDelegate, AVAudioPlayerDelegate {
    static func main() {
        if CommandLine.arguments.dropFirst().first == "--cli" {
            CLI.main(Array(CommandLine.arguments.dropFirst(2)))
            return
        }
        let application = NSApplication.shared
        let delegate = App()
        application.setActivationPolicy(.regular)
        application.delegate = delegate
        withExtendedLifetime(delegate) { application.run() }
    }

    var window:NSWindow!
    var web:WKWebView!
    var credentials = ""
    var remembered = false
    var warning = ""
    let library = Library.local
    var pending:Synthesis?
    var player:AVAudioPlayer?
    var latest:(Record,Clip)?
    var clock:Timer?
    var records:[Record] = []
    var voices:Set<String> = []
    var cache:[String:[Float]] = [:]

    func applicationDidFinishLaunching(_ notification:Notification) {
        setupMenus()
        #if !PREVIEW
        do { credentials = try Credentials.read(); remembered = !credentials.isEmpty }
        catch { warning = error.localizedDescription }
        #endif
        records = library.all()
        let size = NSSize(width:1080, height:740)
        let frame = NSScreen.main?.visibleFrame.size ?? size
        let rect = NSRect(x:0,y:0,width:min(size.width, frame.width-32),height:min(size.height,frame.height-25))
        window = NSWindow(contentRect:rect,styleMask:[.titled,.closable,.miniaturizable,.resizable,.fullSizeContentView],backing:.buffered,defer:false)
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width:860,height:622)
        window.title = "声笺配音"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.appearance = NSAppearance(named:.aqua)
        window.backgroundColor = NSColor.white
        window.isMovableByWindowBackground = true
        window.center()
        #if !PREVIEW
        window.setFrameAutosaveName("ShengjianMain")
        #endif
        let dir = Bundle.main.resourceURL!.appendingPathComponent("Web")
        if let data = try? Data(contentsOf:dir.appendingPathComponent("voices.json")),
           let list = try? JSONSerialization.jsonObject(with:data) as? [[String:String]] {
            voices = Set(list.compactMap{$0["id"]})
        }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.addScriptMessageHandler(self,contentWorld:.page,name:"studio")
        web = WKWebView(frame:rect,configuration:config)
        web.navigationDelegate = self
        web.allowsBackForwardNavigationGestures = false
        web.autoresizingMask = [.width,.height]
        web.underPageBackgroundColor = .white
        window.contentView = web
        web.loadFileURL(dir.appendingPathComponent("index.html"),allowingReadAccessTo:dir)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
    }

    func setupMenus() {
        let top = NSMenu()
        func menu(_ name:String,_ entries:[(String,String,String)]) {
            let item = NSMenuItem()
            top.addItem(item)
            let list = NSMenu(title:name)
            item.submenu = list
            for (title,selector,key) in entries {
                if title.isEmpty { list.addItem(.separator()); continue }
                let button = NSMenuItem(title:title,action:NSSelectorFromString(selector),keyEquivalent:key)
                if selector == "apiSettings:" { button.target = self }
                list.addItem(button)
            }
        }
        menu("声笺配音",[("关于声笺配音","orderFrontStandardAboutPanel:",""),("API 设置…","apiSettings:",","),("","",""),
                     ("隐藏声笺配音","hide:","h"),("退出声笺配音","terminate:","q")])
        menu("编辑",[("撤销","undo:","z"),("重做","redo:","Z"),("","",""),("剪切","cut:","x"),("拷贝","copy:","c"),("粘贴","paste:","v"),("全选","selectAll:","a")])
        menu("窗口",[("最小化","performMiniaturize:","m"),("缩放","performZoom:",""),("关闭","performClose:","w")])
        NSApp.mainMenu = top
    }
    @objc func apiSettings(_ sender:Any?) { web.evaluateJavaScript("window.openSettings?.()") }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification:Notification) { pending?.cancel(); player?.stop() }
    func webView(_ webView:WKWebView,decidePolicyFor action:WKNavigationAction,decisionHandler:@escaping(WKNavigationActionPolicy)->Void) {
        let url = action.request.url
        decisionHandler(url?.isFileURL == true && url?.lastPathComponent == "index.html" && action.targetFrame?.isMainFrame == true ? .allow:.cancel)
    }
    func webViewWebContentProcessDidTerminate(_ webView:WKWebView) {
        player?.pause()
        webView.reload()
    }
    func keyState() -> [String:Any] { ["configured":!credentials.isEmpty, "remembered":remembered] }

    typealias Reply = (Any?,String?)->Void
    func userContentController(_ controller:WKUserContentController,didReceive message:WKScriptMessage,replyHandler reply:@escaping Reply) {
        guard message.frameInfo.isMainFrame, message.frameInfo.request.url?.isFileURL == true,
              let input = message.body as? [String:Any], let action = input["action"] as? String else { reply(nil,"无效请求。"); return }
        do {
            switch action {
            case "init":
                let voiceData = try Data(contentsOf:Bundle.main.resourceURL!.appendingPathComponent("Web/voices.json"))
                reply(["state":keyState(),"voices":try JSONSerialization.jsonObject(with:voiceData),
                       "warning":warning,"last":records.first?.dict ?? [:]],nil)
                warning = ""
            case "help","plan":
                let url = action == "plan" ? "https://console.volcengine.com/ark/region:cn-beijing/subscription/agent-plan" : "https://ark.volcengine.com/region:cn-beijing/docs/agent-plan-personal-voice-model"
                NSWorkspace.shared.open(URL(string:url)!)
                reply(true,nil)
            case "setKey":
                let submitted = (input["key"] as? String ?? "").trimmingCharacters(in:.whitespacesAndNewlines)
                let value = submitted.isEmpty ? credentials : submitted
                guard !value.isEmpty,value.utf8.count <= 1024,value.utf8.allSatisfy({(33...126).contains($0)}) else {
                    throw Problem("请粘贴完整的专属 API Key，不含空格或换行。")
                }
                let save = input["remember"] as? Bool == true
                #if !PREVIEW
                if save || remembered { try Credentials.change(save ? value:"") }
                #endif
                credentials = value
                remembered = save
                reply(keyState(),nil)
            case "forget":
                #if !PREVIEW
                try Credentials.change("")
                #endif
                credentials = ""
                remembered = false
                reply(keyState(),nil)
            case "presets":
                reply(try library.presets(),nil)
            case "savePreset","removePreset":
                let name = (input["name"] as? String ?? "").trimmingCharacters(in:.whitespacesAndNewlines)
                var preset:Preset?
                if action == "savePreset" {
                    preset = try JSONDecoder().decode(Preset.self,from:JSONSerialization.data(withJSONObject:input))
                    guard let preset, preset.name==name,voices.contains(preset.speaker) else {throw Problem("预设信息有误。")}
                }
                try library.changePreset(name:name,add:preset)
                reply(try library.presets(),nil)
            case "import": importScript(reply)
            case "generate":
                guard pending == nil else { throw Problem("上一段配音正在生成，请稍候。") }
                let data = try JSONSerialization.data(withJSONObject:input["script"] ?? [:])
                let script = try JSONDecoder().decode(Script.self,from:data)
                try script.validate()
                guard voices.contains(script.speaker) else { throw Problem("请从音色库选择音色。") }
                let job = Synthesis()
                player?.pause()
                #if PREVIEW
                let _ = try script.request(key:credentials)
                pending = job
                DispatchQueue.main.asyncAfter(deadline:.now()+0.3) {
                    self.pending = nil
                    do {
                        let fixture = URL(fileURLWithPath:ProcessInfo.processInfo.environment["TEST_DATA"]!).appendingPathComponent(script.format+".jsonl")
                        var stream = ResponseStream()
                        try stream.feed(Data(contentsOf:fixture))
                        var clip = try stream.finish(wav:script.format=="wav")
                        if !script.subtitle { clip.srt = "" }
                        try self.accept(script,clip,reply)
                    } catch { reply(nil,error.localizedDescription) }
                }
                #else
                try job.run(script,key:credentials) { [weak self] result in
                    guard let self else { return }
                    self.pending = nil
                    do { try self.accept(script,try result.get(),reply) } catch { reply(nil,error.localizedDescription) }
                }
                pending = job
                #endif
            case "stop":
                pending?.cancel()
                reply(true,nil)
            case "history":
                records = library.all()
                reply(records.map{$0.dict},nil)
            case "select","delete":
                guard let id = input["id"] as? String, let item = records.first(where:{$0.id.uuidString==id}) else {
                    throw Problem("找不到这条记录。")
                }
                if action == "delete" {
                    try library.trash(item)
                    if item.id == latest?.0.id { player?.stop(); player = nil; latest = nil; clock?.invalidate() }
                    records.removeAll{$0.id == item.id}
                    cache.removeValue(forKey:id)
                    reply(true,nil)
                } else {
                    let clip = try library.load(item)
                    let play = try AVAudioPlayer(data:clip.audio)
                    attach(item,clip,play)
                    reply(status(item,true),nil)
                }
            case "play":
                guard let player else { throw Problem("没有可播放的配音。") }
                if player.isPlaying { player.pause() } else {
                    if player.currentTime >= player.duration-0.01 { player.currentTime = 0 }
                    guard player.play() else { throw Problem("无法播放，请检查音频输出设备。") }
                }
                updateTime()
                reply(true,nil)
            case "seek":
                if let player, let fraction = input["position"] as? Double { player.currentTime = player.duration * min(1,max(0,fraction)) }
                updateTime()
                reply(true,nil)
            case "export": try export(input["srt"] as? Bool == true, reply)
            default: throw Problem("无法识别这个操作。")
            }
        } catch { reply(nil,error.localizedDescription) }
    }

    func accept(_ script:Script,_ clip:Clip,_ reply:@escaping Reply) throws {
        guard let player = try? AVAudioPlayer(data:clip.audio), player.duration > 0 else {
            throw Problem("收到的音频无法解码，请检查服务状态。")
        }
        let item = Record(id:UUID(),date:Date().timeIntervalSince1970,script:script,seconds:player.duration,hasSrt:!clip.srt.isEmpty)
        attach(item,clip,player)
        var saved = true
        do { try library.save(item,clip); records.insert(item,at:0) } catch { saved = false }
        reply(status(item,saved),nil)
    }
    func status(_ item:Record,_ saved:Bool) -> [String:Any] {
        let key = item.id.uuidString
        if cache[key] == nil { cache[key] = Library.waveform(library.audioPath(item)) }
        return ["item":item.dict,"peaks":cache[key] ?? [],"saved":saved]
    }
    func attach(_ item:Record,_ clip:Clip,_ play:AVAudioPlayer) {
        player?.stop()
        player = play
        play.delegate = self
        latest = (item,clip)
        clock?.invalidate()
    }
    func updateTime() {
        guard let player else { return }
        clock?.invalidate()
        tick()
        if player.isPlaying {
            clock = Timer.scheduledTimer(withTimeInterval:0.08,repeats:true) { [weak self] _ in self?.tick() }
        }
    }
    func tick() {
        guard let player else { return }
        web.evaluateJavaScript("window.tick?.(\(player.currentTime),\(player.isPlaying))")
    }
    func audioPlayerDidFinishPlaying(_ player:AVAudioPlayer,successfully flag:Bool) {
        if self.player === player {
            clock?.invalidate()
            web.evaluateJavaScript("window.tick?.(\(player.duration),false)")
        }
    }

    func export(_ srt:Bool,_ reply:@escaping Reply) throws {
        guard let (item,clip) = latest else { throw Problem("还没有生成配音。") }
        guard !srt || !clip.srt.isEmpty else { throw Problem("这次配音没有可用字幕。") }
        let data = srt ? Data(clip.srt.utf8):clip.audio
        let ext = srt ? "srt":item.script.format
        let panel = NSSavePanel()
        let prefix = String(item.script.text.filter{$0.isLetter || $0.isNumber}.prefix(16))
        panel.nameFieldStringValue = (prefix.isEmpty ? "声笺配音":prefix) + "." + ext
        if let kind = UTType(filenameExtension:ext) { panel.allowedContentTypes = [kind] }
        panel.canCreateDirectories = true
        panel.beginSheetModal(for:window) { result in
            guard result == .OK, let url = panel.url else { reply(false,nil); return }
            do { try data.write(to:url,options:.atomic); reply(true,nil) } catch { reply(nil,error.localizedDescription) }
        }
    }
    func importScript(_ reply:@escaping Reply) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText,UTType(filenameExtension:"md") ?? .text]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.beginSheetModal(for:window) { result in
            guard result == .OK, let url = panel.url else { reply("",nil); return }
            do {
                guard (try url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0) < 500000 else {
                    throw Problem("文稿过长，请分段导入。")
                }
                let str = try String(contentsOf:url,encoding:.utf8).trimmingCharacters(in:.whitespacesAndNewlines)
                guard !str.isEmpty else { throw Problem("所选文稿为空。") }
                reply(str,nil)
            } catch { reply(nil,"无法导入，请使用 UTF-8 文本。\n" + error.localizedDescription) }
        }
    }
    #if PREVIEW
    func webView(_ webView:WKWebView,didFinish navigation:WKNavigation!) { runUIChecks(self) }
    #endif
}
