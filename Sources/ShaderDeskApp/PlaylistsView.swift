import SwiftUI
import SDCore

struct PlaylistsView: View {
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var engine: EngineController
    @State private var editingPlaylist: Playlist?

    var body: some View {
        Group {
            if store.playlists.isEmpty {
                ContentUnavailableView {
                    Label("No Playlists", systemImage: "play.square.stack")
                } description: {
                    Text("A playlist rotates through wallpapers automatically.")
                } actions: {
                    Button("New Playlist") { createPlaylist() }
                }
            } else {
                List {
                    ForEach(store.playlists) { playlist in
                        PlaylistRow(playlist: playlist) { editingPlaylist = playlist }
                    }
                }
            }
        }
        .navigationTitle("Playlists")
        .toolbar {
            ToolbarItem {
                Button { createPlaylist() } label: {
                    Label("New Playlist", systemImage: "plus")
                }
            }
        }
        .sheet(item: $editingPlaylist) { playlist in
            PlaylistEditor(playlist: playlist)
        }
    }

    private func createPlaylist() {
        let playlist = Playlist(name: "New Playlist", itemIDs: store.items.map(\.id))
        store.addPlaylist(playlist)
        editingPlaylist = playlist
    }
}

private struct PlaylistRow: View {
    let playlist: Playlist
    let onEdit: () -> Void
    @EnvironmentObject private var store: LibraryStore

    private var isActive: Bool {
        store.assignments.globalItem == playlist.id
            || store.assignments.perDisplay.values.contains(playlist.id)
    }

    private var currentName: String {
        store.currentItemID(inPlaylist: playlist.id)
            .flatMap { store.item(withID: $0)?.name } ?? "empty"
    }

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(playlist.name).fontWeight(.medium)
                    if isActive {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    }
                }
                Text("\(playlist.itemIDs.count) wallpapers · \(intervalLabel)"
                     + (playlist.shuffle ? " · shuffled" : "")
                     + " · now: \(currentName)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Use") { store.assignments.globalItem = playlist.id }
            Button { store.advancePlaylist(playlist.id) } label: {
                Image(systemName: "forward.frame")
            }
            .help("Next wallpaper")
            Button { onEdit() } label: {
                Image(systemName: "slider.horizontal.3")
            }
            .help("Edit playlist")
        }
        .padding(.vertical, 4)
        .contextMenu {
            Button("Delete", role: .destructive) { store.removePlaylist(playlist.id) }
        }
    }

    private var intervalLabel: String {
        guard let minutes = playlist.intervalMinutes else { return "manual" }
        if minutes % 60 == 0 { return "every \(minutes / 60) h" }
        return "every \(minutes) min"
    }
}

private struct PlaylistEditor: View {
    @State var playlist: Playlist
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dismiss) private var dismiss

    private let intervals: [(String, Int?)] = [
        ("1 minute", 1), ("5 minutes", 5), ("15 minutes", 15), ("30 minutes", 30),
        ("1 hour", 60), ("6 hours", 360), ("Daily", 1440), ("Manual only", nil),
    ]

    var body: some View {
        VStack(spacing: 0) {
            Form {
                TextField("Name", text: $playlist.name)
                Picker("Change every", selection: $playlist.intervalMinutes) {
                    ForEach(intervals, id: \.1) { label, minutes in
                        Text(label).tag(minutes)
                    }
                }
                Toggle("Shuffle", isOn: $playlist.shuffle)
                Toggle("Change on wake from sleep", isOn: $playlist.changeOnWake)

                Section("Wallpapers") {
                    ForEach(store.items) { item in
                        Toggle(item.name, isOn: Binding(
                            get: { playlist.itemIDs.contains(item.id) },
                            set: { included in
                                if included {
                                    if !playlist.itemIDs.contains(item.id) {
                                        playlist.itemIDs.append(item.id)
                                    }
                                } else {
                                    playlist.itemIDs.removeAll { $0 == item.id }
                                }
                            }
                        ))
                    }
                }
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("Done") {
                    store.updatePlaylist(playlist)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding()
        }
        .frame(width: 420, height: 480)
    }
}
