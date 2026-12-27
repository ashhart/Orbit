import SwiftUI
import QuickLook
import UniformTypeIdentifiers

struct FilesView: View {
    let session: Session
    @Bindable var browser: RemoteBrowser
    @Environment(\.dynamicTypeSize) var textSize
    @Environment(\.accessibilityReduceMotion) private var reduced
    @AppStorage("files.grid") var grid = true
    @AppStorage("files.sort") private var order = FileOrder.name
    @AppStorage("files.hidden") var hidden = false
    @State var query = ""
    @State var selecting = false
    @State var selected = Set<Data>()
    @State var upload: ImportSource?
    @State private var prompt: Prompt?
    @State private var userInput = ""
    @State private var confirmFolders = [RemoteItem]()
    @State var localFolders = [URL]()

    enum Prompt: String, Identifiable {
        case folder = "New Folder", path = "Go to Folder"
        var id: Self { self }
    }
    enum ImportSource: Identifiable {
        case files, folder
        var id: Self { self }
    }
    private enum FileOrder: String, CaseIterable {
        case name = "Name", date = "Date Modified", size = "Size"
    }

    var showGrid: Bool { grid && !textSize.isAccessibilitySize }
    var visible: [RemoteItem] {
        browser.items.filter {
            (hidden || !$0.name.hasPrefix(".")) && (query.isEmpty || $0.name.localizedStandardContains(query))
        }.sorted { a,b in
            if a.folder != b.folder { return a.folder }
            switch order {
            case .date where a.modified != b.modified: return (a.modified ?? .distantPast) > (b.modified ?? .distantPast)
            case .size where !a.folder && a.size != b.size: return (a.size ?? 0) > (b.size ?? 0)
            default: return a.name.localizedStandardCompare(b.name) == .orderedAscending
            }
        }
    }

    private var navigation: some View {
        content
            .navigationTitle("Files")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if !session.embedded {
                        Button(action: session.disconnect) { Image(systemName: "xmark") }.accessibilityLabel("Disconnect")
                    }
                }
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 2) {
                        Text(session.mac.name).font(.headline).lineLimit(1)
                        HStack(spacing: 4) {
                            Image(systemName: "lock.fill").foregroundStyle(.mint)
                            Text("SFTP · \(session.route?.rawValue ?? "")").foregroundStyle(.secondary)
                        }.font(.caption2.weight(.medium))
                    }.accessibilityElement(children: .combine)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if selecting {
                        Button("Done") { endSelection() }
                    } else {
                        options.disabled(!localFolders.isEmpty)
                    }
                }
            }
    }

    private func picker(_ kind: ImportSource) -> some View {
        let types: [UTType] = kind == .folder ? [UTType.folder] : [UTType.data]
        return SystemPicker(types: types, multiple: kind == .files) { urls in
            upload = nil
            guard !session.requiresUnlock, !urls.isEmpty else { return }
            if kind == .folder { localFolders = urls } else { browser.upload(urls) }
        }
    }

    @ViewBuilder private func output(_ batch: FileBatch) -> some View {
        if batch.preview {
            LocalPreview(batch: batch).privateWhileInactive()
        } else {
            SystemPicker(export: batch) { result in
                browser.prepared = nil
                if !result.isEmpty {
                    browser.message = ["Saved to Files", browser.message].compactMap { $0 }.joined(separator: " · ")
                    endSelection()
                }
            }
        }
    }

    var body: some View {
        NavigationStack {
            navigation
                .sheet(item: $upload, content: picker)
                .sheet(item: $browser.prepared, content: output)
                .alert(prompt?.rawValue ?? "", isPresented: .init(get: { prompt != nil }, set: { if !$0 { prompt = nil } }),
                       presenting: prompt) { type in
                    TextField(type == .folder ? "Name" : "Folder path", text: $userInput)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button("Cancel", role: .cancel) {}
                    Button(type == .folder ? "Create" : "Go") {
                        if type == .folder { browser.createFolder(userInput.trim) }
                        else { go(userInput.trim) }
                    }.disabled(userInput.trim.isEmpty)
                }
                .confirmationDialog("Save folders and their contents, including hidden files?",
                    isPresented: .init(get: { !confirmFolders.isEmpty }, set: { if !$0 { confirmFolders = [] } }),
                    titleVisibility: .visible, presenting: confirmFolders) { items in
                        Button("Save to Files") { browser.download(items) }
                    } message: { _ in Text("Links and special files will be skipped.") }
                .problem($browser.error)
        }
        .tint(.action)
        .onChange(of: browser.path) { query = ""; endSelection() }
        .onChange(of: query) { selected.removeAll() }
        .onChange(of: hidden) { selected.removeAll() }
        .onChange(of: browser.items) { selected.formIntersection(browser.items.map(\.id)) }
        .task(id: browser.message) {
            guard browser.message != nil else { return }
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { browser.message = nil }
        }
    }

    private var content: some View {
        let entries = visible
        return ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 17) {
                    header(entries.count).id("top")
                    if browser.loading && browser.path.isEmpty {
                        ProgressView("Opening files…").frame(maxWidth: .infinity, minHeight: 200)
                    } else if browser.path.isEmpty {
                        ContentUnavailableView {
                            Label("Couldn’t open Files", systemImage: "externaldrive.badge.exclamationmark")
                        } actions: {
                            Button("Try Again") { browser.refresh() }.buttonStyle(.bordered)
                        }
                    } else if entries.isEmpty {
                        if query.isEmpty {
                            ContentUnavailableView {
                                Label("This folder is empty", systemImage: "folder")
                            } actions: {
                                Button("Upload Files") { upload = .files }.buttonStyle(.bordered)
                            }
                        } else { ContentUnavailableView.search(text: query) }
                    } else if showGrid {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 99, maximum: 146), spacing: 11, alignment: .top)], spacing: 12) {
                            ForEach(entries) { item in tile(item, compact: false) }
                        }.padding(.top, 3)
                    } else {
                        LazyVStack(spacing: 0) {
                            ForEach(entries) { item in
                                HStack(spacing: 4) {
                                    tile(item, compact: true)
                                    if !selecting && item.kind == .file {
                                        Button { save([item]) } label: {
                                            Image(systemName: "arrow.down.circle").font(.title2)
                                                .frame(width: 44, height: 44).contentShape(Rectangle())
                                        }.disabled(browser.busy)
                                            .accessibilityLabel("Save \(item.name) to Files")
                                            .accessibilityIdentifier("download." + item.name)
                                    }
                                }
                                if item.id != entries.last?.id { Divider().padding(.leading, 64) }
                            }
                        }.padding(.horizontal, 13).orbitPanel(23)
                    }
                }.padding(.horizontal, 18).padding(.top, 9).padding(.bottom, 18)
                    .frame(maxWidth: 1060).frame(maxWidth: .infinity)
                    .animation(reduced ? nil : .smooth(duration: 0.25), value: showGrid)
                    .animation(reduced ? nil : .smooth(duration: 0.23), value: selecting)
            }
            .disabled(!localFolders.isEmpty)
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: browser.path) { reader.scrollTo("top", anchor: .top) }
            .refreshable { if !browser.busy { browser.refresh() } }
            .safeAreaInset(edge: .bottom, spacing: 6) { controls }
            .background { OrbitBackdrop(quiet: true) }
        }
    }

    var options: some View {
        Menu {
            Button("New Folder", systemImage: "folder.badge.plus") { ask(.folder) }
                .disabled(browser.busy || browser.path.isEmpty)
            Button("Go to Folder", systemImage: "arrow.right.folder") { ask(.path) }.disabled(browser.busy)
            Button("Refresh", systemImage: "arrow.clockwise", action: browser.refresh).disabled(browser.busy)
            Picker("Sort By", selection: $order) {
                ForEach(FileOrder.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.menu)
            Toggle("Show Hidden Files", systemImage: "eye", isOn: $hidden)
            Divider()
            Button("Open SSH", systemImage: "terminal") { session.switchTo(.terminal) }.disabled(browser.busy)
            Button("Screen Sharing", systemImage: "display") { session.switchTo(.desktop) }.disabled(browser.busy)
            Button("Minimize", systemImage: "rectangle.on.rectangle") { session.minimize() }.disabled(browser.busy)
        } label: { Image(systemName: "ellipsis").frame(minWidth: 30, minHeight: 30) }
            .accessibilityLabel("File options").accessibilityIdentifier("fileOptions")
    }

    private func endSelection() { selecting = false; selected.removeAll() }
    func save(_ items: [RemoteItem]) {
        if items.contains(where: \.folder) { confirmFolders = items }
        else { browser.download(items) }
    }
    func ask(_ type: Prompt) {
        userInput = type == .path ? browser.path : ""
        prompt = type
    }
    func go(_ input: String) {
        if input == "~" { browser.navigate(".") }
        else if input.hasPrefix("~/") { browser.navigate(browser.home + String(input.dropFirst())) }
        else if input.hasPrefix("/") { browser.navigate(input) }
        else { browser.navigate(browser.path + "/" + input) }
    }
}
