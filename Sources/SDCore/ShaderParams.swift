import Foundation

/// Editor-adjustable shader parameter declared in-source:
///     // @param speed 0.1 5.0 1.0
/// (name, min, max, default). Values are injected as `#define name value`
/// at compile time — no uniform plumbing, identical for GLSL and MSL.
public struct ShaderParam: Identifiable, Equatable {
    public var name: String
    public var min: Double
    public var max: Double
    public var value: Double
    public var id: String { name }

    public init(name: String, min: Double, max: Double, value: Double) {
        self.name = name
        self.min = min
        self.max = max
        self.value = value
    }

    public static let pragmaPrefix = "// @param "

    public static func parse(from source: String) -> [ShaderParam] {
        source.split(separator: "\n").compactMap { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix(pragmaPrefix) else { return nil }
            let fields = trimmed.dropFirst(pragmaPrefix.count)
                .split(separator: " ").map(String.init)
            guard fields.count == 4,
                  let min = Double(fields[1]), let max = Double(fields[2]),
                  let value = Double(fields[3]), min < max,
                  fields[0].allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" }),
                  fields[0].first?.isLetter == true else { return nil }
            return ShaderParam(name: fields[0], min: min, max: max,
                               value: Swift.min(Swift.max(value, min), max))
        }
    }

    /// `#define` block prepended to the user source at compile time.
    public static func defineBlock(_ params: [ShaderParam]) -> String {
        guard !params.isEmpty else { return "" }
        return params
            .map { "#define \($0.name) (\(String(format: "%.6f", $0.value)))" }
            .joined(separator: "\n") + "\n"
    }

    /// Rewrite pragma default values in the source (used on save so the
    /// slider positions persist).
    public static func updatingDefaults(in source: String, params: [ShaderParam]) -> String {
        let byName = Dictionary(uniqueKeysWithValues: params.map { ($0.name, $0) })
        return source.split(separator: "\n", omittingEmptySubsequences: false).map { line -> String in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix(pragmaPrefix) else { return String(line) }
            let fields = trimmed.dropFirst(pragmaPrefix.count).split(separator: " ").map(String.init)
            guard fields.count == 4, let param = byName[fields[0]] else { return String(line) }
            let indent = line.prefix { $0 == " " || $0 == "\t" }
            return "\(indent)\(pragmaPrefix)\(param.name) \(fields[1]) \(fields[2]) \(formatValue(param.value))"
        }.joined(separator: "\n")
    }

    private static func formatValue(_ v: Double) -> String {
        String(format: "%g", (v * 1e6).rounded() / 1e6)
    }
}
