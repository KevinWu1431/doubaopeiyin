import Cocoa
import WebKit

func runUIChecks(_ app:App) {
    Task { @MainActor in
        func wait(_ ns:UInt64=250000000) async throws { try await Task.sleep(nanoseconds:ns) }
        func evaluate(_ code:String) async throws {
            let value = try await app.web.evaluateJavaScript(code)
            print(String(describing:value))
        }
        func snapshot(_ name:String) async throws {
            let img = try await app.web.takeSnapshot(configuration:nil)
            let bmp = NSBitmapImageRep(data:img.tiffRepresentation!)!
            let url = URL(fileURLWithPath:ProcessInfo.processInfo.environment["TEST_DATA"]!).appendingPathComponent(name+".png")
            try bmp.representation(using:.png,properties:[:])!.write(to:url)
        }
        do {
            try await wait(700000000)
            try await snapshot("window")
            for button in [NSWindow.ButtonType.closeButton,.miniaturizeButton,.zoomButton] {
                let view = app.window.standardWindowButton(button)!
                let pt = view.convert(NSPoint(x:view.bounds.midX,y:view.bounds.midY),to:nil)
                var root = app.window.contentView!; while let ancestor = root.superview {root=ancestor}
                print("control",button,pt, root.hitTest(pt) ?? "nil")
            }
            var root = app.window.contentView!; while let ancestor = root.superview {root=ancestor}
            print("API hit",root.hitTest(NSPoint(x:app.window.frame.width-80,y:app.window.frame.height-32)) ?? "nil")
            try await evaluate("document.body.dataset.ready || 'not ready'")
            try await evaluate("document.querySelector('[data-sample]').click();document.querySelector('#generate').click();document.querySelector('#api').open")
            try await wait()
            try await snapshot("settings")
            try await evaluate("document.querySelector('#secret').value='offline-test'; document.querySelector('#save').click(); true")
            try await wait()
            try await evaluate("document.querySelector('#speaker').click();document.querySelectorAll('#list button').length")
            try await wait()
            try await snapshot("picker")
            try await evaluate("document.querySelectorAll('#list button')[1].click();document.querySelector('#subs').click();document.querySelector('#generate').click();true")
            try await wait(1200000000)
            try await snapshot("complete")
            try await evaluate("document.querySelector('#trackTitle').textContent+' '+document.querySelector('#toast').textContent")
            guard let latest=app.latest,latest.0.hasSrt,latest.0.script.format=="mp3",app.records.count==1 else {print("bad mp3");exit(1)}
            try await evaluate("document.querySelectorAll('#format button')[1].click();document.querySelector('#generate').click();true")
            try await wait(1000000000)
            guard let latest=app.latest,latest.0.script.format=="wav",app.records.count==2 else {print("bad wav");exit(1)}
            try await evaluate("document.querySelector('#history').click();true")
            try await wait()
            try await snapshot("history")
            try await evaluate("document.querySelectorAll('#records .record')[1].firstElementChild.click(); true")
            try await wait()
            try await evaluate("document.querySelector('#seek').value=500;document.querySelector('#seek').dispatchEvent(new Event('input'));true")
            try await wait()
            guard app.latest!.0.script.format=="mp3",app.player!.currentTime>1 else {print("history/seek failed");exit(1)}
            try await evaluate("document.querySelector('#presetBtn').click();true")
            try await wait()
            try await snapshot("presets")
            try await evaluate("document.querySelector('#presetList button').click();if(!document.querySelector('#styleInput').value.includes('电台')) throw new Error('empty preset');document.querySelector('#styleInput').value='很温暖，像轻轻地说晚安。'; document.querySelector('#styleInput').dispatchEvent(new Event('input'));document.querySelector('#presetBtn').click();true")
            try await wait()
            try await evaluate("document.querySelector('#presetName').value='轻声晚安';document.querySelector('#savePreset').click();true")
            try await wait()
            let saved=try app.library.custom()
            guard saved.count==1, saved[0].rate == -10, saved[0].name=="轻声晚安", saved[0].style=="很温暖，像轻轻地说晚安。" else {exit(2)}
            print("PASS: presets")
            print("PASS: WebKit, settings, MP3, SRT, WAV, history, player seeking")
            exit(0)
        } catch { print(error as NSError);exit(1) }
    }
}
