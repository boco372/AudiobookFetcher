import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject var local: LocalStore
    @EnvironmentObject var transfer: TransferModel

    @AppStorage("serverAddress") private var address = "http://192.168.1.15:8080/audiobooks/"
    @State private var path: [URL] = []
    @State private var pickingFolder = false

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
                    Text("The server folder that contains your Author folders.")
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
                    Text("Audiobook folder on this phone")
                } footer: {
                    Text("Choose the same folder you use in the audiobook player.")
                }

                Section {
                    Button {
                        if let client { path.append(client.root) }
                    } label: {
                        Label("Browse Server", systemImage: "network")
                    }
                    .disabled(client == nil || local.rootURL == nil)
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
            .navigationTitle("Audiobook Fetcher")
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
        .fileImporter(isPresented: $pickingFolder, allowedContentTypes: [.folder]) { result in
            switch result {
            case .success(let url): local.setRoot(url)
            case .failure(let error): local.errorMessage = error.localizedDescription
            }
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
