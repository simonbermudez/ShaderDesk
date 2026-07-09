import Foundation
import Metal

/// Runtime MSL compilation with diagnostics parsed out of the Metal compiler log.
public enum MSLCompiler {
    /// Compile an MSL source string. `userLineOffset` is subtracted from
    /// reported line numbers so errors point into the user's portion of a
    /// source that had a header prepended.
    public static func makeLibrary(
        device: any MTLDevice,
        source: String,
        userLineOffset: Int = 0
    ) throws -> any MTLLibrary {
        do {
            return try device.makeLibrary(source: source, options: nil)
        } catch {
            let log = (error as NSError).localizedDescription
            throw ShaderCompileError(diagnostics: parse(log: log, offset: userLineOffset), log: log)
        }
    }

    /// Metal log lines look like `program_source:12:34: error: use of undeclared …`.
    static func parse(log: String, offset: Int) -> [ShaderDiagnostic] {
        var diagnostics: [ShaderDiagnostic] = []
        for rawLine in log.split(separator: "\n") {
            let parts = rawLine.split(separator: ":", maxSplits: 4, omittingEmptySubsequences: false)
            guard parts.count == 5, parts[0].hasSuffix("program_source"),
                  let line = Int(parts[1]), let column = Int(parts[2]) else { continue }
            let kind = parts[3].trimmingCharacters(in: .whitespaces)
            guard kind == "error" || kind == "warning" else { continue }
            diagnostics.append(ShaderDiagnostic(
                line: max(1, line - offset),
                column: column,
                message: parts[4].trimmingCharacters(in: .whitespaces),
                severity: kind == "error" ? .error : .warning
            ))
        }
        return diagnostics
    }
}
