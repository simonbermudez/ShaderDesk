import SwiftUI
import SDCore

/// System-Settings-style monitor arrangement canvas: displays are drawn to
/// scale in their real positions; click one to choose its wallpaper.
struct DisplaysView: View {
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var engine: EngineController
    @State private var selectedDisplay: String?

    var body: some View {
        VStack(spacing: 20) {
            Picker("Mode", selection: $store.assignments.mode) {
                Text("Cloned").tag(MultiDisplayMode.cloned)
                Text("Per Display").tag(MultiDisplayMode.independent)
                Text("Spanned").tag(MultiDisplayMode.spanned)
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 400)

            Text(modeCaption)
                .font(.callout)
                .foregroundStyle(.secondary)

            if engine.topology.screens.isEmpty {
                ContentUnavailableView(
                    "Engine Stopped",
                    systemImage: "display.trianglebadge.exclamationmark",
                    description: Text("Start the wallpaper engine to see your displays.")
                )
            } else {
                ArrangementCanvas(selection: $selectedDisplay)
                    .frame(maxWidth: 640, maxHeight: 360)

                if store.assignments.mode == .independent, let selectedDisplay,
                   let screen = engine.topology.screens.first(where: { $0.id == selectedDisplay }) {
                    perDisplayPicker(for: screen)
                } else if store.assignments.mode != .independent {
                    globalPicker
                }
            }
            Spacer()
        }
        .padding(24)
        .navigationTitle("Displays")
    }

    private var modeCaption: String {
        switch store.assignments.mode {
        case .cloned: "Every display shows the same wallpaper, phase-locked."
        case .independent: "Each display shows its own wallpaper. Click a display to assign one."
        case .spanned: "One wallpaper stretches seamlessly across all displays."
        }
    }

    private var globalPicker: some View {
        Picker("Wallpaper", selection: Binding(
            get: { store.assignments.globalItem ?? WallpaperItem.builtinAurora.id },
            set: { store.assignments.globalItem = $0 }
        )) {
            ForEach(store.items) { item in
                Text(item.name).tag(item.id)
            }
        }
        .frame(maxWidth: 400)
    }

    private func perDisplayPicker(for screen: ScreenInfo) -> some View {
        Picker("\(screen.name)", selection: Binding(
            get: {
                store.assignments.perDisplay[screen.id]
                    ?? store.assignments.globalItem
                    ?? WallpaperItem.builtinAurora.id
            },
            set: { store.assignments.perDisplay[screen.id] = $0 }
        )) {
            ForEach(store.items) { item in
                Text(item.name).tag(item.id)
            }
        }
        .frame(maxWidth: 400)
    }
}

private struct ArrangementCanvas: View {
    @Binding var selection: String?
    @EnvironmentObject private var engine: EngineController
    @EnvironmentObject private var store: LibraryStore

    var body: some View {
        GeometryReader { proxy in
            let union = engine.topology.unionFrame
            let scale = min(proxy.size.width / union.width, proxy.size.height / union.height) * 0.92
            let offset = CGPoint(
                x: (proxy.size.width - union.width * scale) / 2,
                y: (proxy.size.height - union.height * scale) / 2
            )

            ForEach(engine.topology.screens) { screen in
                let rect = canvasRect(for: screen, union: union, scale: scale, offset: offset)
                DisplayTile(screen: screen, isSelected: selection == screen.id,
                            assignedName: assignedName(for: screen))
                    .frame(width: rect.width, height: rect.height)
                    .position(x: rect.midX, y: rect.midY)
                    .onTapGesture { selection = screen.id }
            }
        }
    }

    /// AppKit global coords (bottom-left origin) → view coords (top-left).
    private func canvasRect(for screen: ScreenInfo, union: CGRect, scale: CGFloat, offset: CGPoint) -> CGRect {
        CGRect(
            x: offset.x + (screen.frame.minX - union.minX) * scale,
            y: offset.y + (union.maxY - screen.frame.maxY) * scale,
            width: screen.frame.width * scale,
            height: screen.frame.height * scale
        )
    }

    private func assignedName(for screen: ScreenInfo) -> String {
        let id = store.assignments.item(forDisplay: screen.id)
        return id.flatMap { store.item(withID: $0)?.name } ?? "—"
    }
}

private struct DisplayTile: View {
    let screen: ScreenInfo
    let isSelected: Bool
    let assignedName: String

    var body: some View {
        RoundedRectangle(cornerRadius: 6)
            .fill(.blue.opacity(isSelected ? 0.55 : 0.3))
            .overlay {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(isSelected ? Color.accentColor : .secondary.opacity(0.5),
                                  lineWidth: isSelected ? 2.5 : 1)
            }
            .overlay {
                VStack(spacing: 2) {
                    Text(screen.name)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                    Text(assignedName)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .padding(4)
            }
    }
}
