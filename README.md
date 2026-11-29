# Audiobook Fetcher – setup

A separate app that browses your web server, lets you tick folders and files,
shows the total download size against the free space on the phone, helps you
delete things on the phone if there isn't enough room, and then downloads.

It saves into the same audiobook folder the player app uses, so downloaded
books appear in the player after **⋯ ▸ Rescan Folder**.

## 1. Create the project (in Xcode)
1. **File ▸ New ▸ Project ▸ iOS ▸ App**. Product Name: `AudiobookFetcher`, Interface: **SwiftUI**, Language: **Swift**.
2. In the sidebar, delete the two files Xcode made (`AudiobookFetcherApp.swift` and `ContentView.swift`): right-click ▸ Delete ▸ **Move to Trash**.
3. Drag these ten files into the project (tick "Copy items if needed"):
   `FetcherApp.swift, Models.swift, ServerClient.swift, LocalStore.swift, CleanupModel.swift,`
   `TransferModel.swift, ContentView.swift, BrowseView.swift, ReviewView.swift, CleanupView.swift`
4. Click the project ▸ target **AudiobookFetcher**:
   - **General ▸ Minimum Deployments**: iOS **17.0**.
   - **Signing & Capabilities ▸ Team**: your Apple ID.
   - **Info** tab: add **App Transport Security Settings** (Dictionary) with **Allow Local Networking = YES**
     (or **Allow Arbitrary Loads = YES** if that fails), and add **Privacy - Local Network Usage Description**
     with text like "Download audiobooks from a server on your network".
5. Choose your iPhone as the run destination and press ▶.

## 2. Tidy the player app
In the Audiobooks project: delete `DownloadManager.swift` and `DownloadView.swift`
(Move to Trash) and replace `LibraryView.swift` and `SettingsView.swift` with the new versions.
The ATS / Local Network entries in the player's Info tab are no longer needed (you can leave them).

## 3. Using it
1. **Choose Folder…** – pick the same audiobook folder you use in the player.
2. Check the server address (default `http://192.168.1.15:8080/audiobooks/`), then **Browse Server**.
3. Tap a folder's name to open it. Tap the circle to the left of any folder or file to tick it.
   A ticked folder is downloaded with everything inside it. **Review N selected** appears at the bottom.
4. **Review** works out the total size (it asks the server for each file's size) and compares it with the
   free space. Files you already have (same size) are skipped and not counted.
5. If there isn't enough room it says how much to free. **Choose Items to Delete…** opens your audiobook
   folder: tick folders or files, see their sizes and the running total, then **Delete**.
   Free space and the download size update, then **Download**.
6. Keep the app open while downloading. The screen stays awake. Cancel any time; a half-finished file is never left in your library.

## Notes
- Only audio files (mp3, m4a, m4b) and folders are shown.
- A 200 MB safety margin is always kept free (`reserveBytes` in `TransferModel.swift`).
- If a file doesn't report its size, the total is marked as possibly higher.
