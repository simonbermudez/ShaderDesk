import Foundation

/// An editor-consumable compiler message with a line number in the USER's
/// source (prelude/header offsets already subtracted).
public struct ShaderDiagnostic: Sendable, Equatable {
    public enum Severity: Sendable { case error, warning }
    /// 1-based line in the user's source; nil when the message has no location.
    public var line: Int?
    public var column: Int?
    public var message: String
    public var severity: Severity

    public init(line: Int? = nil, column: Int? = nil, message: String, severity: Severity = .error) {
        self.line = line
        self.column = column
        self.message = message
        self.severity = severity
    }
}

/// Compilation failure carrying structured diagnostics plus the raw log.
public struct ShaderCompileError: Error, LocalizedError {
    public var diagnostics: [ShaderDiagnostic]
    public var log: String

    public init(diagnostics: [ShaderDiagnostic], log: String) {
        self.diagnostics = diagnostics
        self.log = log
    }

    public var errorDescription: String? {
        diagnostics.first.map { d in
            d.line.map { "line \($0): \(d.message)" } ?? d.message
        } ?? log
    }
}
