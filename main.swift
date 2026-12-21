import AppKit

// 私有框架 DisplayServices：系统设置-显示器里的亮度滑块走的就是它
let ds = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
let dsGet = unsafeBitCast(dlsym(ds, "DisplayServicesGetBrightness"),
                          to: (@convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32).self)
let dsSet = unsafeBitCast(dlsym(ds, "DisplayServicesSetBrightness"),
                          to: (@convention(c) (UInt32, Float) -> Int32).self)

// 外接屏：第一块非内建显示器（每次现取，插拔后 ID 可能变）
func externalDisplay() -> CGDirectDisplayID? {
    var ids = [CGDirectDisplayID](repeating: 0, count: 16)
    var n: UInt32 = 0
    CGGetOnlineDisplayList(16, &ids, &n)
    return ids.prefix(Int(n)).first { CGDisplayIsBuiltin($0) == 0 }
}

func brightness(_ id: CGDirectDisplayID) -> Float? {
    var b: Float = 0
    return dsGet(id, &b) == 0 ? b : nil
}

// 环境光传感器：IOKit 私有的 IOHIDEventSystemClient，直接读 lux，与内建屏亮度无关
let iokit = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW)
let hidCreate = unsafeBitCast(dlsym(iokit, "IOHIDEventSystemClientCreate"),
                              to: (@convention(c) (CFAllocator?) -> Unmanaged<AnyObject>).self)
let hidSetMatching = unsafeBitCast(dlsym(iokit, "IOHIDEventSystemClientSetMatching"),
                                   to: (@convention(c) (AnyObject, CFDictionary) -> Void).self)
let hidCopyServices = unsafeBitCast(dlsym(iokit, "IOHIDEventSystemClientCopyServices"),
                                    to: (@convention(c) (AnyObject) -> Unmanaged<CFArray>?).self)
let hidCopyEvent = unsafeBitCast(dlsym(iokit, "IOHIDServiceClientCopyEvent"),
                                 to: (@convention(c) (AnyObject, Int64, Int32, Int64) -> Unmanaged<AnyObject>?).self)
let hidEventFloat = unsafeBitCast(dlsym(iokit, "IOHIDEventGetFloatValue"),
                                  to: (@convention(c) (AnyObject, Int32) -> Double).self)
let hidClient = hidCreate(kCFAllocatorDefault).takeRetainedValue()
let alsService: AnyObject? = {
    hidSetMatching(hidClient, ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 4] as CFDictionary)
    return (hidCopyServices(hidClient)?.takeRetainedValue() as? [AnyObject])?.first
}()

// 环境光强度：log10(1 + lux)，人眼对亮度的感受接近对数
func lightLevel() -> Float? {
    let kAmbientLightType: Int64 = 12
    guard let s = alsService, let e = hidCopyEvent(s, kAmbientLightType, 0, 0)?.takeRetainedValue() else { return nil }
    return Float(log10(1 + hidEventFloat(e, Int32(kAmbientLightType << 16))))
}

// follow：是否跟随环境光；luxRatio：外屏亮度 = 环境光强度 × luxRatio
let defaults = UserDefaults.standard
let minFollowBrightness: Float = 0.1  // 联动时的最低亮度，避免关灯后外屏全黑

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    let slider = NSSlider(value: 0, minValue: 0, maxValue: 1, target: nil, action: nil)
    let label = NSTextField(labelWithString: "")
    let followSwitch = NSSwitch()

    func applicationDidFinishLaunching(_ notification: Notification) {
        defaults.register(defaults: ["luxRatio": 0.45])
        scheduleFollow(after: 2)

        item.button?.image = NSImage(systemSymbolName: "sun.max", accessibilityDescription: "外屏亮度")

        slider.target = self
        slider.action = #selector(sliderChanged)
        slider.isContinuous = true
        slider.frame = NSRect(x: 16, y: 6, width: 220, height: 24)
        label.frame = NSRect(x: 16, y: 32, width: 220, height: 18)

        let view = NSView(frame: NSRect(x: 0, y: 0, width: 252, height: 56))
        view.addSubview(label)
        view.addSubview(slider)
        let sliderItem = NSMenuItem()
        sliderItem.view = view

        // 原生拨动开关：左文字右开关，点击不会关闭菜单
        followSwitch.controlSize = .mini
        followSwitch.target = self
        followSwitch.action = #selector(toggleFollow)
        followSwitch.sizeToFit()
        // mini 开关外框固定 54pt，实际只画中间 36pt（每侧留白 9pt），alignmentRectInsets 却报 0，手动补偿以对齐滑块右端 x=236
        followSwitch.setFrameOrigin(NSPoint(x: 236 + 9 - followSwitch.frame.width, y: (30 - followSwitch.frame.height) / 2))
        let switchLabel = NSTextField(labelWithString: "跟随环境光")
        switchLabel.sizeToFit()
        switchLabel.setFrameOrigin(NSPoint(x: 16, y: (30 - switchLabel.frame.height) / 2))
        let switchView = NSView(frame: NSRect(x: 0, y: 0, width: 252, height: 30))
        switchView.addSubview(switchLabel)
        switchView.addSubview(followSwitch)
        let switchItem = NSMenuItem()
        switchItem.view = switchView

        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(sliderItem)
        menu.addItem(switchItem)
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
    }

    // 每次打开菜单时读一次当前亮度，和系统设置里的改动保持一致
    func menuWillOpen(_ menu: NSMenu) {
        // App 不激活时控件按「非活跃」样式绘制，开关打开也不显示蓝色；关菜单时 hide 把焦点还给原来的 App
        NSApp.activate(ignoringOtherApps: true)  // 不带参数的 activate() 是协商式的，实测不会生效
        followSwitch.state = defaults.bool(forKey: "follow") ? .on : .off
        guard let id = externalDisplay() else {
            slider.isEnabled = false
            label.stringValue = "未连接外接显示器"
            return
        }
        slider.isEnabled = true
        slider.floatValue = brightness(id) ?? 0
        updateLabel()
    }

    func menuDidClose(_ menu: NSMenu) {
        NSApp.hide(nil)
    }

    @objc func sliderChanged() {
        guard let id = externalDisplay() else { return }
        _ = dsSet(id, slider.floatValue)
        updateLabel()
        // 联动中手动拖动 = 按当前环境光重新校准
        if defaults.bool(forKey: "follow") { recordRatio() }
    }

    @objc func toggleFollow() {
        let on = followSwitch.state == .on
        defaults.set(on, forKey: "follow")
        if on { recordRatio() }
    }

    // 记下当前「外屏亮度 ÷ 环境光强度」，环境几乎全黑时不记，避免比例失真
    func recordRatio() {
        guard let e = externalDisplay(), let eb = brightness(e),
              let level = lightLevel(), level > 0.1 else { return }
        defaults.set(eb / level, forKey: "luxRatio")
    }

    // 平时每 2 秒检查一次；需要过渡时每 0.1 秒走一步，过渡完再降回 2 秒，省 CPU 和电
    func scheduleFollow(after interval: TimeInterval) {
        Timer.scheduledTimer(withTimeInterval: interval, repeats: false) { _ in
            self.scheduleFollow(after: self.follow() ? 0.1 : 2)
        }
    }

    // 按环境光向目标亮度走一小步（最多 1%），渐变过渡而不是跳变；返回这次是否走了一步。
    // 差距在 2% 以内不动，避免传感器抖动导致来回微调。读不到传感器或没接外屏时跳过
    func follow() -> Bool {
        guard defaults.bool(forKey: "follow"),
              let e = externalDisplay(), let eb = brightness(e), let level = lightLevel() else { return false }
        let target = max(minFollowBrightness, min(1, level * defaults.float(forKey: "luxRatio")))
        let diff = target - eb
        guard abs(diff) > 0.02 else { return false }
        _ = dsSet(e, eb + max(-0.01, min(0.01, diff)))
        return true
    }

    func updateLabel() {
        label.stringValue = "外屏亮度  \(Int((slider.floatValue * 100).rounded()))%"
    }
}

let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
