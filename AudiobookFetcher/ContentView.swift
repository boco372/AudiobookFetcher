import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject var local: LocalStore
    @EnvironmentObject var transfer: TransferModel

    @AppStorage("serverAddress") private var address = "http://192.168.1.15:8080/audiobooks/"
    @State private var path: [URL] = []
    @State private var pickingFolder = false
    @State private var showingStorage = false
    @AppStorage(FileFilter.storageKey) private var filterRaw = FileFilter.all.rawValue

    private var client: ServerClient? { ServerClient(address: address) }

    var body: some View {
        NavigationStack(path: $path) {
            Form {
                Section {
                    TextField("http://192.168.1.15:8080/audiobooks/", text: $address)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Server folder")
                } footer: {
                    Text("The web address of the folder to browse, for example http://192.168.1.15:8080/files/")
                }

                Section {
                    if let root = local.rootURL {
                        LabeledContent("Folder", value: root.lastPathComponent)
                        LabeledContent("Free space", value: formatBytes(local.freeBytes))
                    }
                    Button(local.rootURL == nil ? "Choose Folder…" : "Change Folder…") {
                        pickingFolder = true
                    }
                } header: {
                    Text("Download folder on this phone")
                } footer: {
                    Text("Downloads are saved here, in the same folder layout as the server. For audiobooks, choose the folder your player uses.")
                }

                Section {
                    Picker("Show", selection: $filterRaw) {
                        ForEach(FileFilter.allCases) { option in
                            Text(option.title).tag(option.rawValue)
                        }
                    }
                } header: {
                    Text("File types")
                } footer: {
                    Text("Only these files are shown, and only these are downloaded from folders you tick. Your choice is remembered until you change it.")
                }

                Section {
                    Button {
                        if let client { path.append(client.root) }
                    } label: {
                        Label("Browse Server", systemImage: "network")
                    }
                    .disabled(client == nil || local.rootURL == nil)
                }

                Section {
                    Button {
                        showingStorage = true
                    } label: {
                        Label("Manage Phone Storage", systemImage: "internaldrive")
                    }
                    .disabled(local.rootURL == nil)
                } footer: {
                    Text("See how much space each book takes and delete what you no longer need.")
                }

                if !transfer.selected.isEmpty {
                    Section("Selection") {
                        Button("Review \(transfer.selected.count) selected…") {
                            transfer.showingReview = true
                        }
                        Button("Clear Selection", role: .destructive) {
                            transfer.reset()
                        }
                        .disabled(transfer.phase == .downloading)
                    }
                }
            }
            .navigationTitle("File Fetcher")
            .navigationDestination(for: URL.self) { url in
                if let client {
                    BrowseView(dir: url, client: client, path: $path, isRoot: url == client.root)
                }
            }
        }
        .onChange(of: address) {
            // A different server means the old selection no longer applies.
            if transfer.phase != .downloading {
                transfer.reset()
                path = []
            }
        }
        .onChange(of: filterRaw) {
            transfer.invalidatePlan()
        }
        .fileImporter(isPresented: $pickingFolder, allowedContentTypes: [.folder]) { result in
            switch result {
            case .success(let url): local.setRoot(url)
            case .failure(let error): local.errorMessage = error.localizedDescription
            }
        }
        .sheet(isPresented: $showingStorage, onDismiss: {
            local.refreshFreeSpace()
            transfer.recheckLocal(local)
        }) {
            CleanupView()
        }
        .sheet(isPresented: $transfer.showingReview) {
            if let client {
                ReviewView(client: client)
            }
        }
        .alert("Something went wrong",
               isPresented: Binding(get: { local.errorMessage != nil },
                                    set: { if !$0 { local.errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(local.errorMessage ?? "")
        }
        .onAppear { local.refreshFreeSpace() }
    }
}
