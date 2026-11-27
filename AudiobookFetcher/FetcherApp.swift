import SwiftUI

@main
struct AudiobookFetcherApp: App {
    @StateObject private var local = LocalStore()
    @StateObject private var transfer = TransferModel()
    @StateObject private var cleanup = CleanupModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(local)
                .environmentObject(transfer)
                .environmentObject(cleanup)
        }
    }
}
