import Foundation
import IOKit.pwr_mgt

final class SleepShortcut {
    private(set) var enabled = false
    private var hotkey: Hotkey?

    func configure(_ enabled: Bool) throws {
        if enabled == self.enabled { return }
        guard enabled else {
            hotkey?.unregister()
            hotkey = nil
            self.enabled = false
            return
        }
        guard HotkeyCenter.shared.isBindable(.sleep), let hotkey = HotkeyCenter.shared.register(.sleep, action: Self.sleepNow) else {
            throw i18n.failure("Command + L 无法注册，请检查系统快捷键")
        }
        self.hotkey = hotkey
        self.enabled = true
    }

    private static func sleepNow() {
        let port = IOPMFindPowerManagement(mach_port_t(MACH_PORT_NULL))
        IOPMSleepSystem(port)
        IOServiceClose(port)
    }
}

final class KeepAwake {
    private var assertions = KeepAwakeAssertions(
        create: { display in
            var identifier: IOPMAssertionID = 0
            let type = display ? kIOPMAssertionTypePreventUserIdleDisplaySleep : kIOPMAssertionTypePreventUserIdleSystemSleep
            let name = display ? "Nivlet: keep display on" : "Nivlet: keep awake"
            return IOPMAssertionCreateWithName(type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), name as CFString, &identifier) == kIOReturnSuccess ? identifier : nil
        },
        release: { IOPMAssertionRelease($0) == kIOReturnSuccess })

    var isAwake: Bool { assertions.isAwake }
    var keepsDisplayOn: Bool { assertions.keepsDisplayOn }

    func configure(awake: Bool, display: Bool) throws {
        if !awake && !isAwake && !keepsDisplayOn { return }
        let result = assertions.set(awake: awake, display: awake && display)
        if result.ok { return }
        var message = i18n.t("无法更新保持唤醒设置，请重试")
        if !result.restored { message += i18n.t("；部分状态无法恢复，请关闭保持唤醒后重试") }
        throw UserMessage(message)
    }

    @discardableResult
    func stop() -> Bool {
        if !isAwake && !keepsDisplayOn { return true }
        return assertions.stop()
    }
}
