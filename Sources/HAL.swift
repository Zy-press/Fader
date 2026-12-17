import AppKit
import AudioToolbox
import CoreAudio

typealias HALID = AudioObjectID
let global = kAudioObjectPropertyScopeGlobal
let output = kAudioObjectPropertyScopeOutput
let system = HALID(kAudioObjectSystemObject)
let mainVolume = kAudioHardwareServiceDeviceProperty_VirtualMainVolume
let muteKey = kAudioDevicePropertyMute

struct Property: Hashable {
    let id: HALID
    let key: UInt32
    let scope: UInt32
    init(_ id: HALID, _ key: UInt32, _ scope: UInt32 = global) {
        self.id = id
        self.key = key
        self.scope = scope
    }
    var address: AudioObjectPropertyAddress {
        .init(mSelector: key, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
    func scalar<T: Numeric>(_ type: T.Type) -> T? {
        var a = address, data = T.zero, n = UInt32(MemoryLayout<T>.size)
        let result = withUnsafeMutableBytes(of: &data) {
            AudioObjectGetPropertyData(id, &a, 0, nil, &n, $0.baseAddress!)
        }
        return result == 0 ? data : nil
    }
    var string: String? {
        var a = address, data: Unmanaged<CFString>?, n = UInt32(MemoryLayout<CFString?>.size)
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &n, &data) == 0 else { return nil }
        return data?.takeRetainedValue() as String?
    }
    var ids: [HALID] {
        var a = address, n: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &a, 0, nil, &n) == 0, n > 0 else { return [] }
        var data = [HALID](repeating: 0, count: Int(n)/4)
        let result = data.withUnsafeMutableBytes {
            AudioObjectGetPropertyData(id, &a, 0, nil, &n, $0.baseAddress!)
        }
        return result == 0 ? Array(data.prefix(Int(n)/4)) : []
    }
    var writable: Bool {
        var a = address, flag: DarwinBoolean = false
        return AudioObjectIsPropertySettable(id, &a, &flag) == 0 && flag.boolValue
    }
    func write<T: Numeric>(_ value: T) -> Bool {
        var a = address
        return withUnsafeBytes(of: value) {
            AudioObjectSetPropertyData(id, &a, 0, nil, UInt32($0.count), $0.baseAddress!) == 0
        }
    }
}

final class Observers {
    private var live: [Property: AudioObjectPropertyListenerBlock] = [:]
    func watch(_ properties: Set<Property>, changed: @escaping (Property) -> Void) {
        for (p, block) in live where !properties.contains(p) {
            var a = p.address
            AudioObjectRemovePropertyListenerBlock(p.id, &a, .main, block)
            live.removeValue(forKey: p)
        }
        for p in properties where live[p] == nil {
            var a = p.address
            let block: AudioObjectPropertyListenerBlock = { _,_ in changed(p) }
            if AudioObjectAddPropertyListenerBlock(p.id, &a, .main, block) == 0 { live[p] = block }
        }
    }
    func clear() { watch([]) { _ in } }
}

struct Device: Identifiable, Equatable {
    let id: HALID
    let name: String
    static var current: HALID { Property(system,kAudioHardwarePropertyDefaultOutputDevice).scalar(HALID.self) ?? 0 }
    static func list(current: HALID) -> [Self] {
        Property(system,kAudioHardwarePropertyDevices).ids.compactMap { d in
            guard !Property(d,kAudioDevicePropertyStreams,output).ids.isEmpty,
                  let name = Property(d,kAudioObjectPropertyName).string,
                  Property(d,kAudioDevicePropertyDeviceUID).string?.hasPrefix("studio.zypress.fader.") != true,
                  d == current || Property(d,kAudioDevicePropertyDeviceCanBeDefaultDevice,output).scalar(UInt32.self) == 1
            else { return nil }
            return Self(id:d,name:name)
        }
    }
}

struct Source: Identifiable {
    let id: String
    let name: String
    let icon: NSImage
    var objects: [HALID] = []
    var running: Bool { !objects.isEmpty }
    static func identity(_ obj: HALID) -> Source? {
        guard let pid = Property(obj,kAudioProcessPropertyPID).scalar(pid_t.self),
              pid > 0, pid != getpid() else { return nil }
        let running = NSRunningApplication(processIdentifier: pid)
        let bundle = Property(obj,kAudioProcessPropertyBundleID).string ?? running?.bundleIdentifier ?? ""
        var path = [CChar](repeating:0,count:4096)
        let executable = fader_path(pid,&path,4096) > 0 ? String(cString:path) : ""
        let url: URL?
        if let marker = executable.range(of:".app/",options:.caseInsensitive) {
            url = URL(fileURLWithPath:String(executable[..<marker.upperBound]))
        } else if bundle.hasPrefix("com.apple.WebKit.") {
            url = NSWorkspace.shared.urlForApplication(withBundleIdentifier:"com.apple.Safari")
        } else { url = running?.bundleURL }
        let app = url.flatMap { Bundle(url:$0) }
        let key = app?.bundleIdentifier ?? (bundle.isEmpty ? executable : bundle)
        guard !key.isEmpty, key != Bundle.main.bundleIdentifier,
              !["com.apple.audio.coreaudiod","com.apple.audio.audiohald","com.apple.audio.DriverHelper"].contains(key)
        else { return nil }
        let name = (app?.object(forInfoDictionaryKey:"CFBundleDisplayName") as? String)
            ?? (app?.object(forInfoDictionaryKey:"CFBundleName") as? String)
            ?? running?.localizedName ?? (key as NSString).lastPathComponent
        return Source(id:key,name:name,icon:url.map { NSWorkspace.shared.icon(forFile:$0.path) }
                      ?? running?.icon ?? NSImage(systemSymbolName:"waveform",accessibilityDescription:nil)!)
    }
}

struct Plan: Equatable {
    let device: HALID
    let rate: Double
    let ids: [HALID]
    var gain: Float
    func samePath(_ other: Plan) -> Bool {
        device == other.device && ids == other.ids && rate == other.rate
    }
}

enum Health: Equatable { case starting, ok(Float), quiet, failed(Int32) }

// Only this serial queue owns hardware resources. The UI sends snapshots;
// high frequency slider events only update the atomic gain.
final class Engine {
    private let queue = DispatchQueue(label:"studio.zypress.fader.audio",qos:.userInitiated)
    private var routes: [String:(Plan,OpaquePointer)] = [:]
    private var failed: [String:Plan] = [:]
    private var serial = 0
    private var tokens: [String:Int] = [:]
    var report: ((String,Health?) -> Void)?
    private func send(_ key: String,_ state: Health?) {
        DispatchQueue.main.async { [weak self] in self?.report?(key,state) }
    }
    func apply(_ plans: [String:Plan], force: Bool = false) {
        queue.async { [self] in
            for (key,(old,handle)) in routes where force || plans[key]?.samePath(old) != true {
                fader_close(handle)
                routes[key] = nil
                tokens[key] = nil
                send(key,nil)
            }
            for (key,old) in failed where force || plans[key]?.samePath(old) != true {
                failed[key] = nil
                send(key,nil)
            }
            for (key,plan) in plans {
                if let (previous,handle) = routes[key] {
                    if previous.gain != plan.gain {
                        fader_gain(handle,plan.gain)
                        routes[key] = (plan,handle)
                        serial += 1
                        tokens[key] = serial
                        check(key,serial,after:0.16)
                    }
                } else if failed[key] == nil {
                    send(key,.starting)
                    var error: Int32 = 0
                    guard let handle = fader_open(plan.ids,UInt32(plan.ids.count),plan.device,plan.gain,&error) else {
                        failed[key] = plan
                        send(key,.failed(error))
                        continue
                    }
                    routes[key] = (plan,handle)
                    serial += 1
                    tokens[key] = serial
                    check(key, serial, after: 0.4)
                }
            }
        }
    }
    private func check(_ key: String,_ token: Int,after delay: Double) {
        queue.asyncAfter(deadline:.now()+delay) { [weak self] in
            guard let self, self.tokens[key] == token, let (plan,handle) = self.routes[key] else { return }
            if fader_invalid(handle) {
                self.routes[key] = nil
                self.failed[key] = plan
                fader_close(handle)
                self.send(key,.failed(kAudioDeviceUnsupportedFormatError))
            } else if fader_received(handle), abs(fader_ratio(handle) - plan.gain) < 0.0001 {
                self.send(key,.ok(fader_ratio(handle)))
                // Detect a later change of stream layout without polling the UI.
                self.check(key,token,after:10)
            } else {
                if delay >= 3 { self.send(key,.quiet) }
                self.check(key,token,after: delay < 3 ? 3 : 10)
            }
        }
    }
    func stop() {
        queue.sync {
            for (_,handle) in routes.values { fader_close(handle) }
            routes.removeAll()
            failed.removeAll()
            tokens.removeAll()
        }
    }
}
