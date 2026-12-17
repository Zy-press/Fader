import AppKit
import AVFoundation
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let engine = AVAudioEngine()
let player = AVAudioPlayerNode()
let format = AVAudioFormat(standardFormatWithSampleRate:48000,channels:2)!
let audio = AVAudioPCMBuffer(pcmFormat:format,frameCapacity:48000)!
audio.frameLength = 48000
for i in 0..<48000 {
    let t = Double(i)/48000
    let x = Float(0.00060 * sin(2 * Double.pi * Double(Bundle.main.bundleIdentifier!.hasSuffix("2") ? 494 : 392) * t) * pow(sin(Double.pi*t),2))
    audio.floatChannelData![0][i] = x
    audio.floatChannelData![1][i] = x
}
engine.attach(player)
engine.connect(player,to:engine.mainMixerNode,format:format)
try engine.start()
player.scheduleBuffer(audio,at:nil,options:.loops)
player.play()
DispatchQueue.main.asyncAfter(deadline:.now()+95) {
    player.stop()
    engine.stop()
    app.terminate(nil)
}
app.run()
