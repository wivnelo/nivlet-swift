import Foundation

let i18n = I18n(dictionaryDirectory: Bundle.main.resourceURL!.appendingPathComponent("localizations"))

extension I18n {
    func message(_ error: Error) -> String {
        switch error {
        case let failure as Failure: return t(failure)
        case let message as UserMessage: return message.text
        default: return t("保存失败，请检查设置")
        }
    }

    func failure(_ key: String, _ detail: String = "") -> UserMessage { UserMessage(t(key) + detail) }

    func translated(_ parse: () throws -> Value) throws -> Value {
        do { return try parse() } catch { throw UserMessage(message(error)) }
    }
}
