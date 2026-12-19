enum BundleID {
    static func isValid(_ value: Value) -> Bool {
        guard let id = value.string, !id.isEmpty, id.utf8.count <= 255 else { return false }
        let scalars = Array(id.unicodeScalars)
        return isWordCharacter(scalars[0]) && scalars.dropFirst().allSatisfy { isWordCharacter($0) || $0 == "." }
    }

    private static func isWordCharacter(_ scalar: Unicode.Scalar) -> Bool {
        scalar.isASCII && (("a"..."z").contains(scalar) || ("A"..."Z").contains(scalar) || ("0"..."9").contains(scalar) || scalar == "_" || scalar == "-")
    }
}
