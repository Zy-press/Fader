import AppKit
import SwiftUI

private final class PopoverPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { orderOut(nil) }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var item: NSStatusItem!
    private let mixer = Mixer()
    private var panel: PopoverPanel?
    private var outside: Any?
    private var reopening = false
    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
        if let button = item.button {
            let symbol = NSImage(systemSymbolName:"slider.vertical.3",accessibilityDescription:"Fader")
            symbol?.isTemplate = true
            button.image = symbol
            button.toolTip = "Fader"
            button.action = #selector(toggle)
            button.target = self
        }
        mixer.start()
        if UserDefaults.standard.string(forKey:"welcomeVersion") != "0.2" {
            UserDefaults.standard.set("0.2",forKey:"welcomeVersion")
            DispatchQueue.main.asyncAfter(deadline:.now()+0.25) { [weak self] in self?.show() }
        }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication,hasVisibleWindows flag: Bool) -> Bool {
        show()
        return true
    }
    @objc private func toggle() {
        if panel?.isVisible == true { dismiss() }
        else if !reopening { show() }
    }
    private func show() {
        if panel?.isVisible == true { return }
        mixer.refresh()
        let p = PopoverPanel(contentRect:NSRect(x:0,y:0,width:350,height:300),styleMask:[.borderless],backing:.buffered,defer:false)
        p.level = .popUpMenu
        p.hidesOnDeactivate = false
        p.isOpaque = false
        p.isReleasedWhenClosed = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.transient]
        p.delegate = self
        panel = p
        let view = MixerPanel(mixer:mixer).onGeometryChange(for:CGSize.self) { $0.size } action: { [weak self,weak p] size in
            DispatchQueue.main.async {
                guard let self, let p, self.panel === p else { return }
                self.position(p,size:size)
            }
        }
        let host = NSHostingView(rootView:view)
        host.sizingOptions = []
        p.contentView = host
        position(p,size:host.fittingSize)
        NSApp.activate()
        p.makeKeyAndOrderFront(nil)
        outside = NSEvent.addGlobalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown,.otherMouseDown]) { [weak self] _ in
            self?.dismiss()
        }
    }
    private func position(_ p:NSPanel,size:CGSize) {
        guard let button = item.button, let w = button.window, let screen = w.screen ?? NSScreen.main,
              size.height > 1 else { return }
        let anchor = w.convertToScreen(button.convert(button.bounds,to:nil))
        let rect = screen.visibleFrame
        let x = max(rect.minX+6,min(rect.maxX-size.width-6,anchor.midX-size.width/2))
        let y = max(rect.minY+5,min(rect.maxY,anchor.minY)-size.height-5)
        let next = NSRect(x:x,y:y,width:size.width,height:size.height).integral
        if p.frame != next { p.setFrame(next,display:true); p.invalidateShadow() }
    }
    private func dismiss() {
        if let outside { NSEvent.removeMonitor(outside); self.outside = nil }
        let old = panel
        panel = nil
        old?.delegate = nil
        old?.orderOut(nil)
    }
    func windowDidResignKey(_ notification: Notification) {
        guard let p = notification.object as? NSPanel, panel === p else { return }
        if let button = item.button, let window = button.window,
           window.frame.contains(NSEvent.mouseLocation) {
            reopening = true
            DispatchQueue.main.asyncAfter(deadline:.now()+0.18) { [weak self] in self?.reopening = false }
        }
        dismiss()
    }
    func applicationWillTerminate(_ notification: Notification) {
        dismiss()
        mixer.stop()
    }
}
let app = NSApplication.shared
let delegate = AppDelegate()
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()
