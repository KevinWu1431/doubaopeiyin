import Foundation
import AVFoundation

@main enum Core {
    static func main() throws {
        func refused(_ name:String,_ task:() throws->Void) {
            do { try task(); fatalError("expected failure "+name) } catch { print("OK  "+name) }
        }
        let sample = Script(text:"窗外，月亮升起来了。",speaker:"zh_male_m191_uranus_bigtts",rate:10,volume:-10,style:"轻柔",format:"wav",subtitle:true)
        let req=try sample.request(key:"local-test")
        precondition(req.value(forHTTPHeaderField:"X-Api-Resource-Id")=="seed-tts-2.0")
        precondition(req.url?.absoluteString=="https://openspeech.bytedance.com/api/v3/plan/tts/unidirectional")
        let body=try JSONSerialization.jsonObject(with:req.httpBody!) as! [String:Any]
        let params=body["req_params"] as! [String:Any]
        let opts=params["audio_params"] as! [String:Any]
        precondition(opts["format"] as! String=="pcm" && opts["sample_rate"] as! Int==24000)
        precondition(params["speaker"] as! String==sample.speaker)
        precondition(!String(decoding:req.httpBody!,as:UTF8.self).contains("local-test"))
        refused("header injection"){_=try sample.request(key:"a\nb")}
        var tooLong=sample;tooLong.text=String(repeating:"啊",count:3001)
        refused("over limit"){try tooLong.validate()}
        let pcm = Data(repeating:0,count:48000)
        let sound = "{\"code\":0,\"data\":\""+pcm.base64EncodedString()+"\"}"
        let cap = #"{"sentence":{"text":"测试。","words":[{"startTime":0.12,"endTime":0.89}]}}"#
        let end = #"{"code":20000000}"#
        let data=Data((cap+"\r\n"+sound+"\n\n"+end).utf8)
        var stream=ResponseStream()
        for i in stride(from:0,to:data.count,by:17){ try stream.feed(data[i..<min(data.count,i+17)]) }
        let clip=try stream.finish(wav:true)
        precondition(clip.audio.count==48044 && clip.audio.suffix(48000)==pcm)
        let player=try AVAudioPlayer(data:clip.audio)
        precondition(abs(player.duration-1)<0.001)
        precondition(clip.srt=="1\n00:00:00,120 --> 00:00:00,890\n测试。\n")
        for (name,raw) in [("missing success code",sound),("empty audio",end),("broken JSON","{"),("invalid audio",#"{"data":"%"}"#),("service error",sound+"\n"+#"{"code":45000000,"message":"speaker permission denied"}"#)] {
            refused(name){var s=ResponseStream();try s.feed(Data(raw.utf8));_=try s.finish(wav:false)}
        }
        print("PASS: protocol, auth header, split frames, timestamps and audio decoding")
    }
}
