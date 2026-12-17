import AppKit
import AudioToolbox
import ServiceManagement
import SwiftUI

struct Level: Codable, Equatable {
    var percent = 100
    var muted = false
    var gain: Float { muted ? 0 : Float(min(100,max(0,percent)))/100 }
    mutating func change(_ value: Int) {
        percent = min(100,max(0,value))
        muted = false
    }
    mutating func toggle() {
        if percent == 0 { percent = 100; muted = false }
        else { muted.toggle() }
    }
}
struct Mix {
    static func plans(_ sources: [Source], _ levels: [String:Level], device: HALID, rate: Double, paused: Bool) -> [String:Plan] {
        guard !paused, device != 0 else { return [:] }
        var plans = [String:Plan]()
        for s in sources where s.running {
            guard let v = levels[s.id], v.gain < 1 else { continue }
            plans[s.id] = Plan(device:device, rate:rate, ids:s.objects.sorted(), gain:v.gain)
        }
        return plans
    }
}

final class Mixer: ObservableObject {
    private let defaults = UserDefaults.standard
    private let engine = Engine()
    private let observers = Observers()
    private var refreshTask: DispatchWorkItem?
    private var known = [String:Source]()
    private var rate = 0.0
    private var lastPlans: [String:Plan] = [:]
    private var sleeping = false
    private var wsTokens: [NSObjectProtocol] = []
    @Published var sources: [Source] = []
    @Published var devices: [Device] = []
    @Published var device: HALID = 0
    @Published var master: Int?
    @Published var muted = false
    @Published var canMute = false
    @Published var levels: [String:Level] = [:]
    @Published var health: [String:Health] = [:]
    @Published var message: String?
    @Published var paused = false { didSet { reconcile() } }
    @Published var remember = true {
        didSet {
            defaults.set(!remember,forKey:"forget")
            persist()
        }
    }
    @Published var chinese = true {
        didSet { defaults.set(chinese,forKey:"zh") }
    }
    @Published var login = SMAppService.mainApp.status == .enabled
    var name: String { devices.first { $0.id == device }?.name ?? tr("没有可用的输出设备","No output device") }
    func tr(_ zh: String, _ en: String) -> String { chinese ? zh : en }

    init() {
        chinese = defaults.object(forKey:"zh") as? Bool ?? (Locale.preferredLanguages.first?.hasPrefix("zh") == true)
        remember = !defaults.bool(forKey:"forget")
        if remember, let data = defaults.data(forKey:"levels"),
           let saved = try? JSONDecoder().decode([String:Level].self,from:data) { levels = saved }
        // Don't leave a development signal generator in the user's app list.
        if levels.removeValue(forKey:"studio.zypress.signaltest") != nil { persist() }
        engine.report = { [weak self] key,state in
            guard let self, self.health[key] != state else { return }
            self.health[key] = state
        }
    }
    func start() {
        let center = NSWorkspace.shared.notificationCenter
        wsTokens.append(center.addObserver(forName:NSWorkspace.willSleepNotification,object:nil,queue:.main) { [weak self] _ in
            self?.sleeping = true
            self?.reconcile()
        })
        wsTokens.append(center.addObserver(forName:NSWorkspace.didWakeNotification,object:nil,queue:.main) { [weak self] _ in
            self?.sleeping = false
            self?.schedule()
        })
        refresh()
    }
    func stop() {
        refreshTask?.cancel()
        observers.clear()
        for t in wsTokens { NSWorkspace.shared.notificationCenter.removeObserver(t) }
        engine.stop()
    }
    func schedule() {
        guard refreshTask == nil else { return }
        let task = DispatchWorkItem { [weak self] in
            self?.refreshTask = nil
            self?.refresh()
        }
        refreshTask = task
        DispatchQueue.main.asyncAfter(deadline:.now()+0.15,execute:task)
    }
    func refresh() {
        let current = Device.current
        if current != device { device = current }
        let all = Device.list(current:current)
        if devices != all { devices = all }
        rate = Property(device,kAudioDevicePropertyNominalSampleRate).scalar(Double.self) ?? 0
        pollMaster()
        var watch: Set<Property> = [Property(system,kAudioHardwarePropertyDefaultOutputDevice),
            Property(system,kAudioHardwarePropertyDevices),Property(system,kAudioHardwarePropertyProcessObjectList),
            Property(system,kAudioHardwarePropertyServiceRestarted)]
        if current != 0 {
            watch.formUnion([Property(current,mainVolume,output), Property(current,kAudioDevicePropertyVolumeScalar,output),
                             Property(current,muteKey,output),Property(current,kAudioDevicePropertyNominalSampleRate)])
        }
        var found = [String:Source]()
        for obj in Property(system,kAudioHardwarePropertyProcessObjectList).ids {
            let alive = Property(obj,kAudioProcessPropertyIsRunningOutput)
            let destinations = Property(obj,kAudioProcessPropertyDevices,output)
            watch.insert(alive)
            watch.insert(destinations)
            guard alive.scalar(UInt32.self) == 1, current != 0 else { continue }
            let list = destinations.ids
            guard list.isEmpty || list.contains(current), let source = Source.identity(obj) else { continue }
            if found[source.id] == nil { found[source.id] = source }
            found[source.id]?.objects.append(obj)
            known[source.id] = source
        }
        // Keep adjusted applications available when paused or closed.
        for key in levels.keys where found[key] == nil {
            if known[key] == nil, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier:key) {
                known[key] = Source(id:key,name:url.deletingPathExtension().lastPathComponent,
                                    icon:NSWorkspace.shared.icon(forFile:url.path))
            }
            found[key] = known[key]
        }
        known = known.filter { found[$0.key] != nil }
        sources = found.values.sorted {
            if $0.running != $1.running { return $0.running }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        reconcile()
        observers.watch(watch) { [weak self] p in
            guard let self else { return }
            if p.key == kAudioHardwarePropertyServiceRestarted {
                self.observers.clear()
                self.lastPlans = [:]
                self.engine.apply([:],force:true)
            }
            if [mainVolume,muteKey,kAudioDevicePropertyVolumeScalar].contains(p.key) {
                self.pollMaster()
            } else { self.schedule() }
        }
    }
    func pollMaster() {
        let volume = Property(device,mainVolume,output)
        let flag = Property(device,muteKey,output)
        let value: Int? = device != 0 && volume.writable ? volume.scalar(Float.self).flatMap {
            $0.isFinite ? Int((min(1,max(0,$0))*100).rounded()) : nil
        } : nil
        if master != value { master = value }
        let silent = device != 0 && flag.scalar(UInt32.self) == 1
        let allowed = device != 0 && flag.writable
        if muted != silent { muted = silent }
        if canMute != allowed { canMute = allowed }
    }
    func setOutput(_ id: HALID) {
        if !Property(system,kAudioHardwarePropertyDefaultOutputDevice).write(id) {
            message = tr("切换失败，请在系统设置中检查设备。","Couldn’t switch output. Check Sound settings.")
        }
        schedule()
    }
    func setMaster(_ value: Int) {
        if Property(device,mainVolume,output).write(Float(value)/100) {
            master = value
            if value > 0 && muted && canMute { toggleMaster() }
        } else { pollMaster(); message = tr("无法调节设备音量。","Couldn’t change output volume.") }
    }
    func toggleMaster() {
        if Property(device,muteKey,output).write(UInt32(muted ? 0 : 1)) { muted.toggle(); schedule() }
        else { pollMaster(); message = tr("设备不支持静音。","Mute is unavailable.") }
    }
    func change(_ key: String, _ edit: (inout Level)->Void) {
        var v = levels[key] ?? Level()
        edit(&v)
        levels[key] = v == Level() ? nil : v
        persist()
        reconcile()
    }
    private func persist() {
        if remember {
            let saved = levels.filter { !$0.key.hasPrefix("studio.zypress.signaltest") }
            defaults.set(try? JSONEncoder().encode(saved),forKey:"levels")
        }
        else { defaults.removeObject(forKey:"levels") }
    }
    func reset() {
        levels.removeAll()
        persist()
        paused = false
        refresh()
    }
    func reconcile(force: Bool = false) {
        let next = Mix.plans(sources,levels,device:device,rate:rate,paused:paused || sleeping)
        guard next != lastPlans || force else { return }
        lastPlans = next
        engine.apply(next,force:force)
    }
    func toggleLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            if SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        } catch {
            message = tr("请先移入「应用程序」再设置登录启动。","Move Fader to Applications before enabling login.")
        }
        login = SMAppService.mainApp.status == .enabled
    }
    func settings(_ pane: String) {
        if let url = URL(string:"x-apple.systempreferences:"+pane) { NSWorkspace.shared.open(url) }
    }
}
