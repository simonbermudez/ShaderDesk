import AppKit
import SwiftUI
import SDCore
import UniformTypeIdentifiers

/// Shader editor: code on the left, live preview + parameter sliders on the
/// right, diagnostics along the bottom. Save pushes to the live desktop.
struct EditorWindow: View {
    @StateObject private var state: EditorState

    init(state: EditorState) {
        _state = StateObject(wrappedValue: state)
    }

    private var errorLines: Set<Int> {
        Set(state.diagnostics.compactMap { $0.severity == .error ? $0.line : nil })
    }

    private func exportDocument() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(state.itemName).\(ShaderDocument.pathExtension)"
        panel.allowedContentTypes = [UTType(exportedAs: "com.shaderdesk.shader", conformingTo: .package)]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        state.export(to: url)
    }

    var body: some View {
        VStack(spacing: 0) {
            HSplitView {
                CodeEditorView(text: $state.source, errorLines: errorLines)
                    .frame(minWidth: 320, idealWidth: 520)

                VStack(spacing: 0) {
                    ShaderPreviewView(program: state.compiledProgram)
                        .frame(minWidth: 260, minHeight: 200)

                    if !state.params.isEmpty {
                        ParameterPanel(state: state)
                    }
                }
                .frame(minWidth: 260)
            }

            DiagnosticsBar(diagnostics: state.diagnostics)
        }
        .frame(minWidth: 720, minHeight: 440)
        .navigationTitle("\(state.itemName)\(state.isDirty ? " — Edited" : "")")
        .toolbar {
            ToolbarItem {
                Text(state.language == .msl ? "Metal" : "ShaderToy GLSL")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ToolbarItem {
                Button("Export…") { exportDocument() }
                    .help("Export as a shareable .shaderdesk file")
            }
            ToolbarItem {
                Button("Save") { state.save() }
                    .keyboardShortcut("s")
                    .disabled(!state.isDirty)
                    .help("Save and update the live wallpaper")
            }
        }
    }
}

private struct ParameterPanel: View {
    @ObservedObject var state: EditorState

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                ForEach(state.params) { param in
                    let binding = Binding(
                        get: { param.value },
                        set: { newValue in
                            if let i = state.params.firstIndex(where: { $0.name == param.name }) {
                                state.params[i].value = newValue
                                state.paramChanged()
                            }
                        }
                    )
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(param.name).font(.caption.weight(.medium))
                            Spacer()
                            Text(String(format: "%.3f", param.value))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: binding, in: param.min...param.max)
                    }
                }
                Text("Declare sliders with  // @param name min max default")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            .padding(12)
        }
        .frame(maxHeight: 220)
        .background(.background.secondary)
    }
}

private struct DiagnosticsBar: View {
    let diagnostics: [ShaderDiagnostic]

    var body: some View {
        Group {
            if diagnostics.isEmpty {
                Label("Compiled", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(Array(diagnostics.enumerated()), id: \.offset) { _, d in
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Image(systemName: d.severity == .error
                                      ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                                    .foregroundStyle(d.severity == .error ? .red : .yellow)
                                Text((d.line.map { "Line \($0): " } ?? "") + d.message)
                                    .textSelection(.enabled)
                            }
                            .font(.caption.monospaced())
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 80)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary)
    }
}

import SDShaderCompiler
