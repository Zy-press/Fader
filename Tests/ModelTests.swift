import AppKit
import CoreAudio
@main struct ModelTests {
    static func main() {
        var level = Level()
        precondition(level.gain == 1)
        level.change(31)
        level.toggle()
        precondition(level.gain == 0 && level.percent == 31)
        level.toggle()
        precondition(level.gain == 0.31)
        level.change(-1)
        precondition(level.gain == 0)
        level.toggle()
        precondition(level.gain == 1)
        level.change(110)
        precondition(level == Level())
        let icon=NSImage(size:NSSize(width:1,height:1))
        let a=Source(id:"a",name:"A",icon:icon,objects:[23,12])
        let b=Source(id:"b",name:"B",icon:icon,objects:[19])
        let c=Source(id:"c",name:"C",icon:icon,objects:[])
        let d=Source(id:"d",name:"D",icon:icon,objects:[7])
        let sources=[a,b,c,d]
        var v = ["a":Level(percent:20),"b":Level(percent:74,muted:true),"c":Level(percent:15)]
        func mix(_ pause: Bool = false,_ dev: UInt32 = 1)->[String:Plan] {
            Mix.plans(sources,v,device:dev,rate:48000,paused:pause)
        }
        let initial=mix()
        precondition(initial.count == 2 && initial["a"]!.ids == [12,23] && initial["b"]!.gain == 0)
        precondition(mix(true).isEmpty && mix(false,0).isEmpty)
        precondition(!mix(false,4)["a"]!.samePath(initial["a"]!))
        v["a"]!.change(55)
        precondition(mix()["a"]!.samePath(initial["a"]!) && mix()["a"]!.gain == 0.55)
        let data=try! JSONEncoder().encode(v)
        let saved=try! JSONDecoder().decode([String:Level].self,from:data)
        precondition(v == saved)
        v["a"]!.change(100)
        precondition(mix()["a"] == nil)
        v.removeAll()
        precondition(mix().isEmpty)
        print("PASS: level, mute, grouping, device changes, bypass, persistence and reset.")
    }
}
