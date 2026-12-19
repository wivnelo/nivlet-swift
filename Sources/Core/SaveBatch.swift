struct UserMessage: Error, Equatable {
    let text: String
    let page: String?

    init(_ text: String, page: String? = nil) {
        self.text = text
        self.page = page
    }
}

struct SavePageAdapter {
    var get: () throws -> Value
    var validate: (Value) throws -> Value
    var save: (Value) throws -> Void
    var restore: ((Value, _ attempted: Bool) throws -> Void)?
}

struct SavePlan {
    var pages: [String: Value] = [:]
    var selected: Set<String> = []
    var order: [String] = []
    var before: [String: Value] = [:]
}

struct SaveBatchHooks {
    var validate: (SavePlan) throws -> Void = { _ in }
    var groupPages: (SavePlan) throws -> [String] = { _ in [] }
    var beginGroup: (SavePlan, [String]) throws -> Void = { _, _ in }
    var restoreGroup: (SavePlan, [String]) throws -> Void = { _, _ in }
    var endGroup: () throws -> Void = {}
}

final class SaveBatch {
    static let order = ["generalSection", "windowSection", "inputSection", "clipSection", "captureSection", "translateSection",
                        "systemSection", "browserSection", "launcherSection"]

    private let adapters: [String: SavePageAdapter]
    private let hooks: SaveBatchHooks
    private let t: (String) -> String

    init(adapters: [String: SavePageAdapter], hooks: SaveBatchHooks, translate: @escaping (String) -> String) {
        self.adapters = adapters
        self.hooks = hooks
        t = translate
    }

    private var failure: String { t("保存失败，请检查设置") }

    private func message(of error: Error) -> UserMessage {
        (error as? UserMessage) ?? UserMessage(failure)
    }

    func prepare(_ pages: Value) throws -> SavePlan {
        guard let requested = pages.fields, !requested.isEmpty else {
            if case .array(let items) = pages, !items.isEmpty { throw UserMessage(t("保存页面无效")) }
            throw UserMessage(t("没有需要保存的修改"))
        }
        guard requested.keys.allSatisfy({ adapters[$0] != nil }) else { throw UserMessage(t("保存页面无效")) }
        var plan = SavePlan()
        for page in Self.order {
            guard let adapter = adapters[page] else { continue }
            let current: Value
            do { current = try adapter.get() } catch { throw UserMessage(failure, page: page) }
            plan.pages[page] = current
            if let draft = requested[page] {
                do { plan.pages[page] = try adapter.validate(draft) } catch {
                    throw UserMessage(message(of: error).text, page: page)
                }
                plan.before[page] = current
                plan.selected.insert(page)
                plan.order.append(page)
            }
        }
        if plan.order.isEmpty { throw UserMessage(t("保存页面无效")) }
        do { try hooks.validate(plan) } catch {
            let failure = message(of: error)
            throw UserMessage(failure.text, page: failure.page)
        }
        return plan
    }

    func apply(_ pages: Value) -> Value {
        let plan: SavePlan
        do { plan = try prepare(pages) } catch {
            let failure = message(of: error)
            var result: [String: Value] = ["ok": false, "message": .string(failure.text), "results": []]
            if let page = failure.page { result["failedPage"] = .string(page) }
            return .object(result)
        }
        return Execution(batch: self, plan: plan).run()
    }

    private final class Execution {
        let batch: SaveBatch
        let plan: SavePlan
        var entries: [String: [String: Value]] = [:]
        var result: [String: Value] = ["ok": false]

        init(batch: SaveBatch, plan: SavePlan) {
            self.batch = batch
            self.plan = plan
            for page in plan.order { entries[page] = ["page": .string(page), "status": "pending"] }
        }

        func finish() -> Value {
            result["results"] = .array(plan.order.map { .object(entries[$0]!) })
            return .object(result)
        }

        func save(_ page: String) -> UserMessage? {
            entries[page]!["attempted"] = true
            do { try batch.adapters[page]!.save(plan.pages[page]!) } catch { return batch.message(of: error) }
            return nil
        }

        func restore(_ page: String) -> Bool {
            let adapter = batch.adapters[page]!
            let attempted = entries[page]!["attempted"] == true
            do {
                if let restore = adapter.restore { try restore(plan.before[page]!, attempted) } else { try adapter.save(plan.before[page]!) }
                return true
            } catch { return false }
        }

        func recordCurrent(_ page: String) {
            if let value = try? batch.adapters[page]!.get() { entries[page]!["current"] = value } else { result["recoveryIncomplete"] = true }
        }

        func fail(_ page: String, _ message: String) {
            result["failedPage"] = .string(page)
            result["message"] = .string(message)
            entries[page]?["status"] = "failed"
            entries[page]?["message"] = .string(message)
        }

        func run() -> Value {
            var group: [String] = []
            do {
                for page in try batch.hooks.groupPages(plan) where plan.selected.contains(page) && !group.contains(page) { group.append(page) }
            } catch {
                result["message"] = .string(batch.failure)
                return finish()
            }
            if !group.isEmpty {
                var failedPage = group[0]
                var failure: UserMessage?
                do { try batch.hooks.beginGroup(plan, group) } catch { failure = batch.message(of: error) }
                if failure == nil {
                    for page in group {
                        failedPage = page
                        failure = save(page)
                        if failure != nil { break }
                    }
                }
                if let failure {
                    result["recoveryAttempted"] = true
                    var recovered = (try? batch.hooks.restoreGroup(plan, group)) != nil
                    for page in group {
                        if !restore(page) { recovered = false }
                        entries[page]!["status"] = "failed"
                    }
                    if (try? batch.hooks.endGroup()) == nil { recovered = false }
                    result["recoveryIncomplete"] = .bool(!recovered)
                    group.forEach(recordCurrent)
                    fail(failedPage, failure.text)
                    return finish()
                }
                if (try? batch.hooks.endGroup()) == nil {
                    for page in group {
                        entries[page]!["status"] = "failed"
                        recordCurrent(page)
                    }
                    result["recoveryIncomplete"] = true
                    fail(group[0], batch.failure)
                    return finish()
                }
                for page in group { entries[page]!["status"] = "saved" }
            }
            for page in plan.order where !group.contains(page) {
                if let failure = save(page) {
                    result["recoveryAttempted"] = true
                    result["recoveryIncomplete"] = .bool(!restore(page))
                    recordCurrent(page)
                    fail(page, failure.text)
                    return finish()
                }
                entries[page]!["status"] = "saved"
            }
            result["ok"] = true
            return finish()
        }
    }
}
