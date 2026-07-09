import SwiftUI
import SDCore
import SDShaderCompiler
import UniformTypeIdentifiers

/// The wallpaper library: grid of items with import and assignment actions.
struct LibraryView: View {
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var engine: EngineController
    @State private var importError: String?
    @State private var showingWebPrompt = false
    @State private var webURLText = ""

    private let columns = [GridItem(.adaptive(minimum: 180, maximum: 240), spacing: 16)]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 16) {
                ForEach(store.items) { item in
                    WallpaperCard(item: item)
                }
            }
            .padding()
        }
        .navigationTitle("Wallpapers")
        .toolbar {
            ToolbarItem {
                Menu {
                    Button("New ShaderToy Shader") { newShader(.shadertoy) }
                    Button("New Metal Shader") { newShader(.msl) }
                    Divider()
                    Button("Import Shader File…") { importShaderFile() }
                    Button("Import .shaderdesk…") { importDocument() }
                    Button("New Shader from Clipboard (GLSL)") { importClipboard() }
                    Divider()
                    Button("Import Video…") { importMedia(.video) }
                    Button("Import Image…") { importMedia(.image) }
                    Button("Add Web Wallpaper…") { showingWebPrompt = true }
                } label: {
                    Label("Import", systemImage: "plus")
                }
            }
        }
        .alert("Import Failed", isPresented: .init(
            get: { importError != nil },
            set: { if !$0 { importError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(importError ?? "")
        }
        .alert("Add Web Wallpaper", isPresented: $showingWebPrompt) {
            TextField("https://example.com", text: $webURLText)
            Button("Add") {
                let trimmed = webURLText.trimmingCharacters(in: .whitespaces)
                if let url = URL(string: trimmed), url.scheme != nil {
                    store.addWebWallpaper(name: url.host ?? "Web Page", url: trimmed)
                    webURLText = ""
                } else {
                    importError = "Enter a full URL including https://"
                }
            }
            Button("Cancel", role: .cancel) { webURLText = "" }
        } message: {
            Text("Enter a page URL to use as an animated wallpaper.")
        }
    }

    private func importMedia(_ kind: WallpaperKind) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = kind == .video ? [.movie, .mpeg4Movie, .quickTimeMovie] : [.image]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            do {
                try store.importMedia(from: url, kind: kind)
            } catch {
                importError = "\(url.lastPathComponent): \(error.localizedDescription)"
            }
        }
    }

    @Environment(\.openWindow) private var openWindow

    private func newShader(_ language: ShaderLanguage) {
        do {
            let item = try store.importShader(
                name: language == .msl ? "New Metal Shader" : "New Shader",
                source: language == .msl ? ShaderTemplates.msl : ShaderTemplates.shadertoy,
                language: language
            )
            openWindow(id: "editor", value: item.id)
        } catch {
            importError = error.localizedDescription
        }
    }

    private func importShaderFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [
            UTType(filenameExtension: "glsl") ?? .sourceCode,
            UTType(filenameExtension: "frag") ?? .sourceCode,
            UTType(filenameExtension: "metal") ?? .sourceCode,
        ]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            do {
                let source = try String(contentsOf: url, encoding: .utf8)
                let language: ShaderLanguage = url.pathExtension == "metal" ? .msl : .shadertoy
                try validate(source: source, language: language)
                try store.importShader(
                    name: url.deletingPathExtension().lastPathComponent,
                    source: source,
                    language: language
                )
            } catch {
                importError = "\(url.lastPathComponent): \(error.localizedDescription)"
            }
        }
    }

    private func importDocument() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: ShaderDocument.pathExtension) ?? .package]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            do {
                let doc = try ShaderDocument.read(from: url)
                try validate(source: doc.source, language: doc.language)
                try store.importShader(name: doc.name, source: doc.source, language: doc.language)
            } catch {
                importError = "\(url.lastPathComponent): \(error.localizedDescription)"
            }
        }
    }

    private func importClipboard() {
        guard let source = NSPasteboard.general.string(forType: .string),
              !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            importError = "Clipboard has no text."
            return
        }
        do {
            try validate(source: source, language: .shadertoy)
            try store.importShader(name: "Pasted Shader", source: source, language: .shadertoy)
        } catch {
            importError = error.localizedDescription
        }
    }

    /// Reject broken shaders at import with the translator's diagnostics.
    private func validate(source: String, language: ShaderLanguage) throws {
        if language == .shadertoy {
            _ = try ShaderToyTranslator.translate(source)
        }
        // MSL is validated on first compile against the device.
    }
}

struct WallpaperCard: View {
    let item: WallpaperItem
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var engine: EngineController
    @EnvironmentObject private var thumbnails: ThumbnailStore
    @Environment(\.openWindow) private var openWindow

    private var isActive: Bool {
        store.assignments.globalItem == item.id
            || store.assignments.perDisplay.values.contains(item.id)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            RoundedRectangle(cornerRadius: 8)
                .fill(LinearGradient(colors: gradient, startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(height: 100)
                .overlay {
                    if let thumbnail = thumbnails.thumbnail(for: item) {
                        Image(nsImage: thumbnail)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(height: 100)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    } else {
                        Image(systemName: icon)
                            .font(.system(size: 28))
                            .foregroundStyle(.white.opacity(0.85))
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(alignment: .topTrailing) {
                    if isActive {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.white, .green)
                            .padding(6)
                    }
                }

            HStack {
                VStack(alignment: .leading) {
                    Text(item.name).fontWeight(.medium).lineLimit(1)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }
        }
        .padding(10)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
        .contextMenu {
            if item.kind == .shader && !item.isBuiltin {
                Button("Edit Shader…") { openWindow(id: "editor", value: item.id) }
            }
            if item.kind == .shader {
                Button("Duplicate as Editable Copy") { duplicateForEditing() }
            }
            Button("Set for All Displays") { store.assignments.globalItem = item.id }
            if item.kind == .image {
                Button("Set via System (persists after quit)") { setViaSystem() }
            }
            Menu("Set for Display") {
                ForEach(engine.topology.screens) { screen in
                    Button(screen.name.isEmpty ? screen.id : screen.name) {
                        store.assignments.perDisplay[screen.id] = item.id
                        store.assignments.mode = .independent
                    }
                }
            }
            if !item.isBuiltin {
                Divider()
                Button("Delete", role: .destructive) { store.remove(item) }
            }
        }
        .onTapGesture(count: 2) { store.assignments.globalItem = item.id }
    }

    /// Copy a shader (builtin or stored) into an editable library item and open
    /// it in the editor — the path for tweaking builtin @param sliders.
    private func duplicateForEditing() {
        let source: String
        let language: ShaderLanguage
        if let builtin = ProgramResolver.builtinSource(for: item) {
            (source, language) = builtin
        } else if let text = try? String(contentsOf: store.shaderSourceURL(for: item), encoding: .utf8) {
            source = text
            language = item.language ?? .shadertoy
        } else {
            return
        }
        if let copy = try? store.importShader(name: "\(item.name) Copy", source: source, language: language) {
            openWindow(id: "editor", value: copy.id)
        }
    }

    /// Set this image as the real macOS desktop picture on every screen via
    /// NSWorkspace — zero cost, survives app quit, but no spanning/transitions.
    private func setViaSystem() {
        let url = store.mediaFileURL(for: item)
        for screen in NSScreen.screens {
            try? NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [:])
        }
    }

    private var icon: String {
        switch item.kind {
        case .shader: "sparkles"
        case .video: "film"
        case .image: "photo"
        case .web: "globe"
        }
    }

    private var subtitle: String {
        switch item.kind {
        case .shader: item.language == .msl ? "Metal shader" : "ShaderToy shader"
        case .video: "Video"
        case .image: "Image"
        case .web: "Web page"
        }
    }

    private var gradient: [Color] {
        // Deterministic per-item placeholder colors until thumbnails (Phase 6).
        let seed = abs(item.id.hashValue)
        let hue = Double(seed % 360) / 360.0
        return [Color(hue: hue, saturation: 0.7, brightness: 0.5),
                Color(hue: (hue + 0.12).truncatingRemainder(dividingBy: 1), saturation: 0.8, brightness: 0.25)]
    }
}
