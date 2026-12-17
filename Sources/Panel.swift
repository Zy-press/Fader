import SwiftUI
import AppKit
private typealias LocalState<Value> = SwiftUI.State<Value>

private let aqua = Color(red:0.04,green:0.72,blue:0.83)
private let blue = Color(red:0.12,green:0.43,blue:0.98)
private let ocean = LinearGradient(colors:[blue,aqua],startPoint:.leading,endPoint:.trailing)

private extension View {
    @ViewBuilder func surface() -> some View {
        let shape = RoundedRectangle(cornerRadius:26,style:.continuous)
        if #available(macOS 26,*) { glassEffect(.regular,in:shape) }
        else { background(.regularMaterial,in:shape).overlay(shape.strokeBorder(.white.opacity(0.22))) }
    }
}

private struct CircleButton: View {
    let glyph: String
    let hint: String
    var selected = false
    var action: ()->Void
    @LocalState private var hover = false
    var body: some View {
        Button(action:action) {
            Image(systemName:glyph).font(.system(size:14,weight:.medium))
                .foregroundStyle(selected ? Color.blue : Color.primary.opacity(0.82))
                .frame(width:29,height:29)
                .background(Color.primary.opacity(hover ? 0.13 : 0.055),in:Circle())
                .contentShape(Circle())
        }.buttonStyle(.plain).onHover { hover = $0 }
            .accessibilityLabel(hint).help(hint)
    }
}

private struct Track: View {
    let label: String
    let value: Int
    let dim: Bool
    var large = false
    let set: (Int)->Void
    @LocalState private var hover = false
    @FocusState private var focused: Bool
    @Environment(\.isEnabled) private var enabled
    var body: some View {
        GeometryReader { geo in
            let diameter: CGFloat = large ? 16 : 13
            let track: CGFloat = large ? 9 : 6
            let width = max(1,geo.size.width-diameter)
            let pos = width * CGFloat(value)/100
            ZStack(alignment:.leading) {
                Capsule().fill(.primary.opacity(0.12)).frame(height:track)
                Capsule().fill(ocean).opacity(dim ? 0.28 : 1)
                    .frame(width:pos+diameter/2,height:track)
                Circle().fill(Color.white).frame(width:diameter,height:diameter)
                    .overlay(Circle().stroke(.black.opacity(0.09),lineWidth:0.6))
                    .shadow(color:.black.opacity(0.22),radius:1.8,y:1)
                    .scaleEffect(hover || focused ? 1.12 : 1)
                    .offset(x:pos)
            }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.leading)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance:0).onChanged { gesture in
                    let fraction = (gesture.location.x-diameter/2)/width
                    let next = Int((min(1,max(0,fraction))*100).rounded())
                    if enabled && (next != value || dim) { set(next) }
                })
        }
        .frame(height:large ? 24 : 20)
        .onHover { hover = $0 }
        .focusable().focused($focused)
        .onMoveCommand { direction in
            switch direction {
            case .left,.down: set(max(0,value-1))
            case .right,.up: set(min(100,value+1))
            default: break
            }
        }
        .accessibilityElement(children:.ignore).accessibilityLabel(label)
        .accessibilityValue("\(value)%")
        .accessibilityAdjustableAction { step in
            set(min(100,max(0,value + (step == .increment ? 5 : -5))))
        }
    }
}

struct MixerPanel: View {
    @ObservedObject var mixer: Mixer
    @LocalState private var settings = false
    @LocalState private var confirmReset = false
    private func t(_ zh:String,_ en:String) -> String { mixer.tr(zh,en) }
    private func speaker(_ v:Int,_ muted:Bool) -> String {
        if muted || v == 0 { return "speaker.slash.fill" }
        return v < 34 ? "speaker.wave.1.fill" : v < 67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
    }
    private var top: some View {
        HStack(spacing:8) {
            Image(systemName:"slider.vertical.3").font(.system(size:16,weight:.bold))
                .foregroundStyle(.white).frame(width:30,height:30)
                .background(ocean,in:RoundedRectangle(cornerRadius:10,style:.continuous))
            Text(settings ? t("偏好设置","Settings") : "Fader")
                .font(.system(size:19,weight:.semibold,design:.rounded))
            Spacer()
            if !settings {
                CircleButton(glyph:mixer.paused ? "play.fill" : "pause.fill",
                             hint:mixer.paused ? t("恢复调音","Resume mixing") : t("暂停调音，恢复原声","Bypass all app levels"),
                             selected:mixer.paused) { mixer.paused.toggle() }
            }
            CircleButton(glyph:settings ? "checkmark" : "gearshape",hint:settings ? t("完成","Done") : t("设置","Settings"),
                         selected:settings) { settings.toggle(); confirmReset = false }
        }
    }
    private var deviceIcon:String {
        let s = mixer.name.lowercased()
        if s.contains("airpods") { return "airpodspro" }
        if s.contains("head") || s.contains("耳机") { return "headphones" }
        if s.contains("macbook") { return "laptopcomputer" }
        return "hifispeaker.2.fill"
    }
    private var master: some View {
        VStack(spacing:6) {
            HStack(spacing:7) {
                Image(systemName:deviceIcon).font(.system(size:16,weight:.medium)).foregroundStyle(.blue)
                Menu {
                    ForEach(mixer.devices) { d in
                        Button { mixer.setOutput(d.id) } label: {
                            if mixer.device == d.id { Label(d.name,systemImage:"checkmark") }
                            else { Text(d.name) }
                        }
                    }
                    Divider()
                    Button(t("声音设置…","Sound Settings…")) { mixer.settings("com.apple.Sound-Settings.extension") }
                } label: {
                    HStack(spacing:4) {
                        Text(mixer.name).lineLimit(1).truncationMode(.middle).font(.system(size:13,weight:.semibold))
                        Image(systemName:"chevron.down").font(.system(size:9,weight:.bold)).foregroundStyle(.secondary)
                    }
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize(horizontal:false,vertical:true)
                 .help(t("切换系统输出设备","Select system output"))
                Spacer(minLength:0)
                if let v = mixer.master {
                    Text("\(v)%").font(.system(size:14,weight:.semibold,design:.rounded)).monospacedDigit()
                }
            }
            if let v = mixer.master {
                HStack(spacing:11) {
                    Button { mixer.toggleMaster() } label: {
                        Image(systemName:speaker(v,mixer.muted)).frame(width:21,height:24).foregroundStyle(.secondary)
                    }.buttonStyle(.plain).disabled(!mixer.canMute)
                        .accessibilityLabel(t("切换系统静音","Toggle system mute"))
                    Track(label:mixer.name,value:v,dim:mixer.muted,large:true,set:mixer.setMaster)
                }
            } else {
                Text(mixer.device == 0 ? t("请连接扬声器或耳机","Connect speakers or headphones") :
                        t("请在设备上调节总音量","Adjust master volume on the device"))
                .font(.system(size:12)).foregroundStyle(.secondary).frame(maxWidth:.infinity,alignment:.leading)
            }
        }.padding(.horizontal,14).padding(.vertical,12)
            .background(blue.opacity(0.085),in:RoundedRectangle(cornerRadius:17,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:17,style:.continuous).strokeBorder(.primary.opacity(0.055)))
    }
    private func row(_ src: Source) -> some View {
        let level = mixer.levels[src.id] ?? Level()
        let silent = level.muted || level.percent == 0
        return HStack(spacing:11) {
            Image(nsImage:src.icon).resizable().interpolation(.high).frame(width:37,height:37)
                .opacity(src.running ? 1 : 0.55)
            VStack(spacing:1) {
                HStack(spacing:5) {
                    Text(src.name).lineLimit(1).truncationMode(.tail).font(.system(size:13,weight:.medium))
                    if !src.running { Image(systemName:"moon.zzz").font(.system(size:10)).foregroundStyle(.secondary).help(t("等待播放","Waiting for playback")) }
                    else if case .failed = mixer.health[src.id] { Image(systemName:"exclamationmark.triangle.fill").foregroundStyle(.orange) }
                    else if mixer.health[src.id] == .starting { ProgressView().controlSize(.mini) }
                    Spacer(minLength:0)
                    if case let .ok(ratio) = mixer.health[src.id], !mixer.paused,
                       abs(ratio-level.gain) < 0.0001 {
                        Text(ratio == 0 ? "−∞ dB" : String(format:"%.2f dB",20*log10(ratio)))
                            .font(.system(size:10)).monospacedDigit().foregroundStyle(.secondary)
                            .help(t("实测峰值变化，位于系统总音量之前","Measured peak change before master volume"))
                    }
                    Text("\(level.percent)%").font(.system(size:12,weight:.medium,design:.rounded))
                        .monospacedDigit().foregroundStyle(.secondary)
                }
                Track(label:src.name,value:level.percent,dim:silent) { v in mixer.change(src.id) { $0.change(v) } }
            }
            CircleButton(glyph:speaker(level.percent,silent),
                         hint:silent ? t("取消静音","Unmute") : t("静音","Mute"),selected:silent) {
                mixer.change(src.id) { $0.toggle() }
            }
        }.frame(height:57).padding(.horizontal,3).contextMenu {
            Button(t("恢复原声","Reset level")) { mixer.change(src.id) { $0 = Level() }; mixer.refresh() }
        }
    }
    @ViewBuilder private var rows: some View {
        if mixer.sources.isEmpty {
            VStack(spacing:6) {
                Image(systemName:"waveform").font(.system(size:29,weight:.medium)).foregroundStyle(ocean)
                    .padding(.bottom,4)
                Text(t("等待播放","Waiting for audio")).font(.system(size:14,weight:.semibold))
                Text(t("播放音乐或视频后，应用会出现在这里。","Play music or a video to see the app here."))
                    .font(.system(size:12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }.frame(maxWidth:.infinity).frame(height:124)
        } else {
            HStack {
                Text(mixer.paused ? t("已暂停 · 使用原音量","Paused · Original levels") : t("应用音量","Applications"))
                    .font(.system(size:12,weight:.semibold)).foregroundStyle(.secondary)
                Spacer()
                if confirmReset {
                    Button(t("取消","Cancel")) { confirmReset = false }.buttonStyle(.plain)
                    Button(t("确认重置","Reset all")) { mixer.reset(); confirmReset = false }.buttonStyle(.link)
                } else {
                    Button(t("重置","Reset")) { confirmReset = true }.buttonStyle(.link)
                        .disabled(mixer.levels.isEmpty)
                }
            }.font(.system(size:12)).padding(.horizontal,3)
            ScrollView {
                VStack(spacing:0) { ForEach(mixer.sources) { row($0) } }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height:CGFloat(min(5,mixer.sources.count))*57)
            .padding(.top,-8).disabled(mixer.paused).opacity(mixer.paused ? 0.5 : 1)
        }
    }
    private var problem: String? {
        for h in mixer.health.values {
            if case let .failed(code) = h {
                if code == kAudioDeviceUnsupportedFormatError { return t("此设备的音频格式暂不支持，已保留原声。","Unsupported output format. Original audio retained.") }
                return t("调音未生效（\(code)），请检查系统音频录制权限。","Mixing failed (\(code)). Check system audio access.")
            }
        }
        return mixer.health.values.contains(.quiet) ?
            t("未检测到音频信号。如正在播放，请检查录制权限。","No signal. If audio is playing, check capture access.") : nil
    }
    private var preferences: some View {
        VStack(alignment:.leading,spacing:15) {
            Toggle(t("登录时启动","Open at login"),isOn:Binding(get:{mixer.login},set:mixer.toggleLogin))
            Toggle(t("记住各应用音量","Remember app levels"),isOn:$mixer.remember)
            Picker(t("语言","Language"),selection:$mixer.chinese) {
                Text("简体中文").tag(true)
                Text("English").tag(false)
            }.pickerStyle(.segmented)
            Divider()
            Text(t("音频与隐私","Audio & privacy")).font(.headline)
            Text(t("首次调节应用时，请允许系统音频录制。音频仅在本机实时处理，不保存、不上传。恢复至 100% 并取消静音即可停止处理该应用。",
                   "Allow system audio recording when adjusting an app. Audio is processed locally, never saved or uploaded. Unmute and set an app to 100% to stop processing it."))
                .foregroundStyle(.secondary).font(.system(size:12)).fixedSize(horizontal:false,vertical:true).lineSpacing(3)
            Button(t("打开隐私设置…","Open Privacy Settings…")) { privacy() }.buttonStyle(.link)
        }.toggleStyle(.switch).controlSize(.small).padding(.vertical,5)
    }
    private func privacy() { mixer.settings("com.apple.preference.security?Privacy_ScreenCapture") }
    var body: some View {
        VStack(spacing:14) {
            top
            if settings { preferences }
            else {
                master
                rows
                if let issue = problem, !mixer.paused {
                    VStack(alignment:.leading,spacing:6) {
                        Text(issue).font(.system(size:12)).fixedSize(horizontal:false,vertical:true)
                        HStack {
                            Button(t("隐私设置","Privacy")) { privacy() }
                            Button(t("重试","Retry")) { mixer.reconcile(force:true) }
                            Button(t("暂停调音","Bypass")) { mixer.paused = true }
                        }.buttonStyle(.link)
                    }.frame(maxWidth:.infinity,alignment:.leading)
                }
            }
            if let message = mixer.message {
                HStack {
                    Text(message).font(.caption)
                    Spacer()
                    Button { mixer.message = nil } label: { Image(systemName:"xmark") }.buttonStyle(.plain)
                }
            }
            Divider()
            HStack {
                if settings { Text("Fader  " + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")) }
                else {
                    Button { mixer.settings("com.apple.Sound-Settings.extension") } label: {
                        Label(t("声音设置","Sound Settings"),systemImage:"speaker.wave.2")
                    }
                }
                Spacer()
                Button(t("退出","Quit")) { NSApp.terminate(nil) }.keyboardShortcut("q",modifiers:.command)
            }.font(.system(size:12,weight:.medium)).foregroundStyle(.secondary).buttonStyle(.plain)
        }.padding(18).frame(width:350).fixedSize(horizontal:true,vertical:true).surface()
    }
}
