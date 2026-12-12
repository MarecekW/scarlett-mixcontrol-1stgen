import Foundation

// Text names for outputs and sources (used by scarlett-cli). Every name is
// derived from the connected profile's own tables, so a name means the same
// physical output on every model or it does not resolve (#14).
extension DeviceProfile {
    /// "S/PDIF L" → "spdif-l", "Phones 1 L" → "phones-1-l", "Mix M1" → "mix-m1".
    public static func cliName(_ displayName: String) -> String {
        displayName.lowercased()
            .replacingOccurrences(of: "/", with: "")
            .split(whereSeparator: { !($0.isASCII && ($0.isLetter || $0.isNumber)) })
            .joined(separator: "-")
    }

    static func alnumKey(_ s: String) -> String {
        String(s.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) })
    }

    static func outputKey(_ s: String) -> String {
        var k = alnumKey(s)
        if k.hasPrefix("mon"), !k.hasPrefix("monitor") { k = "monitor" + String(k.dropFirst(3)) }
        if k.hasPrefix("ph"),  !k.hasPrefix("phones")  { k = "phones"  + String(k.dropFirst(2)) }
        return k
    }

    static func sourceKey(_ s: String) -> String {
        var k = alnumKey(s)
        if k.hasPrefix("an"), !k.hasPrefix("analog") { k = "analog" + String(k.dropFirst(2)) }
        if k.count > 1, k.first == "m", k.dropFirst().allSatisfy(\.isNumber) { k = "mix" + k }
        return k
    }

    /// Second name for an output whose pair is a named jack (18i20: Line Out 7 → "phones-1-l").
    public func cliAlias(for out: PhysicalOutput) -> String? {
        guard !out.pairLabel.contains("+") else { return nil }
        let alias = Self.cliName("\(out.pairLabel) \(out.isLeft ? "L" : "R")")
        return alias == Self.cliName(out.displayName) ? nil : alias
    }

    public func output(named name: String) -> PhysicalOutput? {
        let key = Self.outputKey(name)
        return physicalOutputs.first { Self.outputKey(Self.cliName($0.displayName)) == key }
            ?? physicalOutputs.first { cliAlias(for: $0).map(Self.outputKey) == key }
    }

    /// "line-out-7 (phones-1-l)" or "monitor-l".
    public func cliLabel(for out: PhysicalOutput) -> String {
        let name = Self.cliName(out.displayName)
        return cliAlias(for: out).map { "\(name) (\($0))" } ?? name
    }

    public func outputNameList(_ outs: [PhysicalOutput]? = nil) -> String {
        (outs ?? physicalOutputs).map(cliLabel(for:)).joined(separator: " ")
    }

    /// Looks up `name` among `candidates` (default: every source of this profile).
    public func source(named name: String, in candidates: [SourceDescriptor]? = nil) -> SourceDescriptor? {
        let key = Self.sourceKey(name)
        return (candidates ?? sources).first { Self.sourceKey($0.displayName) == key }
    }

    public func sourceNameList(_ candidates: [SourceDescriptor]? = nil) -> String {
        (candidates ?? sources).map { Self.cliName($0.displayName) }.joined(separator: " ")
    }
}
