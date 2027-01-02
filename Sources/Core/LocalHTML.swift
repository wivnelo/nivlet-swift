import Foundation

enum LocalFileState {
    case file, unreadable, missing
}

enum LocalHTML {
    static let extensions: Set = ["html", "htm", "xhtml", "xht"]
    private static let pathCharacters = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~/".utf8)
    private static let suffixCharacters = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~!$&'()*+,;=:@/?".utf8)

    static func normalize(_ url: String, fileState: (String) -> LocalFileState) throws -> String {
        let invalid = Failure("本地 HTML 链接无效")
        let bytes = Array(url.utf8)
        guard bytes.count <= 16384, !bytes.contains(where: isControl) else { throw invalid }
        guard let separator = url.range(of: "://"), isAlphabetic(url[..<separator.lowerBound]),
              url[..<separator.lowerBound].lowercased() == "file" else { throw Failure("仅支持本机 file 链接，不支持远程主机或登录信息") }
        let afterScheme = url[separator.upperBound...]
        guard let slash = afterScheme.firstIndex(of: "/") else { throw Failure("仅支持本机 file 链接，不支持远程主机或登录信息") }
        let authority = afterScheme[..<slash]
        guard authority.isEmpty || authority.lowercased() == "localhost" else { throw Failure("仅支持本机 file 链接，不支持远程主机或登录信息") }
        let rest = afterScheme[slash...]
        let pathEnd = rest.firstIndex { $0 == "?" || $0 == "#" } ?? rest.endIndex
        guard let path = decoded(Array(rest[..<pathEnd].utf8)), path.hasPrefix("/"), !path.hasPrefix("//") else { throw invalid }
        if path.split(separator: "/").contains(where: { $0 == "." || $0 == ".." }) { throw invalid }
        let lastComponent = path.split(separator: "/", omittingEmptySubsequences: false).last ?? ""
        guard let dot = lastComponent.lastIndex(of: "."), lastComponent.index(after: dot) != lastComponent.endIndex,
              extensions.contains(lastComponent[lastComponent.index(after: dot)...].lowercased()) else { throw Failure("本地文件仅支持 .html、.htm、.xhtml 和 .xht") }
        var suffix = String(rest[pathEnd...])
        var normalizedSuffix = ""
        if suffix.hasPrefix("?") {
            let query = suffix.dropFirst().prefix { $0 != "#" }
            guard let encoded = suffixEncoded(Array(query.utf8)) else { throw invalid }
            normalizedSuffix = "?" + encoded
            suffix = String(suffix.dropFirst(1 + query.count))
        }
        if !suffix.isEmpty {
            guard let encoded = suffixEncoded(Array(suffix.dropFirst().utf8)) else { throw invalid }
            normalizedSuffix += "#" + encoded
        }
        switch fileState(path) {
        case .missing: throw Failure("本地 HTML 文件不存在或不是普通文件")
        case .unreadable: throw Failure("无法读取本地 HTML 文件")
        case .file: return "file://" + percentEncoded(Array(path.utf8), keeping: pathCharacters) + normalizedSuffix
        }
    }

    private static func isControl(_ byte: UInt8) -> Bool { byte < 0x20 || byte == 0x7F }

    private static func isAlphabetic(_ text: Substring) -> Bool {
        !text.isEmpty && text.unicodeScalars.allSatisfy { $0.isASCII && $0.properties.isAlphabetic }
    }

    private static func hexValue(_ byte: UInt8) -> UInt8? {
        switch byte {
        case 0x30...0x39: return byte - 0x30
        case 0x41...0x46: return byte - 0x37
        case 0x61...0x66: return byte - 0x57
        default: return nil
        }
    }

    private static func decoded(_ bytes: [UInt8]) -> String? {
        var output: [UInt8] = []
        var index = 0
        while index < bytes.count {
            if bytes[index] == UInt8(ascii: "%") {
                guard index + 2 < bytes.count, let high = hexValue(bytes[index + 1]), let low = hexValue(bytes[index + 2]) else { return nil }
                output.append(high << 4 | low)
                index += 3
            } else {
                output.append(bytes[index])
                index += 1
            }
        }
        guard !output.contains(where: isControl), let text = String(bytes: output, encoding: .utf8) else { return nil }
        return text
    }

    private static func suffixEncoded(_ bytes: [UInt8]) -> String? {
        guard decoded(bytes) != nil else { return nil }
        var parts = ""
        var index = 0
        while index < bytes.count {
            if bytes[index] == UInt8(ascii: "%") {
                parts += String(decoding: bytes[index...index + 2], as: UTF8.self).uppercased()
                index += 3
            } else {
                parts += percentEncoded([bytes[index]], keeping: suffixCharacters)
                index += 1
            }
        }
        return parts
    }

    private static func percentEncoded(_ bytes: [UInt8], keeping allowed: Set<UInt8>) -> String {
        bytes.map { allowed.contains($0) ? String(UnicodeScalar($0)) : String(format: "%%%02X", $0) }.joined()
    }
}
