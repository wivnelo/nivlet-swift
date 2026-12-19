struct KeepAwakeAssertions {
    typealias Create = (_ display: Bool) -> UInt32?
    typealias Release = (_ identifier: UInt32) -> Bool

    private(set) var system: UInt32 = 0
    private(set) var display: UInt32 = 0
    private let create: Create
    private let release: Release

    init(create: @escaping Create, release: @escaping Release) {
        self.create = create
        self.release = release
    }

    var isAwake: Bool { system != 0 }
    var keepsDisplayOn: Bool { display != 0 }

    mutating func set(awake: Bool, display keepDisplay: Bool) -> (ok: Bool, restored: Bool) {
        let previous = (isAwake, keepsDisplayOn)
        if apply(awake: awake, display: keepDisplay) { return (true, true) }
        return (false, apply(awake: previous.0, display: previous.1))
    }

    mutating func stop() -> Bool {
        let displayReleased = drop(\.display)
        let systemReleased = drop(\.system)
        return displayReleased && systemReleased
    }

    private mutating func apply(awake: Bool, display keepDisplay: Bool) -> Bool {
        let keepDisplay = awake && keepDisplay
        if awake && system == 0 {
            guard let identifier = create(false), identifier != 0 else { return false }
            system = identifier
        }
        if keepDisplay && display == 0 {
            guard let identifier = create(true), identifier != 0 else { return false }
            display = identifier
        }
        if !keepDisplay && !drop(\.display) { return false }
        if !awake && !drop(\.system) { return false }
        return true
    }

    private mutating func drop(_ slot: WritableKeyPath<KeepAwakeAssertions, UInt32>) -> Bool {
        guard self[keyPath: slot] != 0 else { return true }
        guard release(self[keyPath: slot]) else { return false }
        self[keyPath: slot] = 0
        return true
    }
}
