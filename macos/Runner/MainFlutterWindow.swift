import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private let audio = MacAudioPlayer()
  private var libraryFolders: [String: URL] = [:]

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    let playback = FlutterMethodChannel(
      name: "poliplay/macos_music", binaryMessenger: flutterViewController.engine.binaryMessenger)
    audio.refresh = { playback.invokeMethod("refresh", arguments: nil) }
    playback.setMethodCallHandler { [weak self] call, result in
      guard let audio = self?.audio else { result(nil); return }
      let args = call.arguments as? [String: Any] ?? [:]
      audio.handle(call.method, args) { response in
        switch response {
        case .success(let state): result(state)
        case .failure(let error):
          result(FlutterError(code: "playback", message: error.localizedDescription, details: nil))
        }
      }
    }

    let channel = FlutterMethodChannel(
      name: "poliplay/library", binaryMessenger: flutterViewController.engine.binaryMessenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self, let argument = call.arguments as? String else {
        result(FlutterError(code: "invalid_argument", message: "Missing folder data", details: nil))
        return
      }
      do {
        switch call.method {
        case "revealNote":
          NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: argument)])
          result(nil)
        case "openNotesFolder":
          if NSWorkspace.shared.open(URL(fileURLWithPath: argument, isDirectory: true)) {
            result(nil)
          } else {
            throw CocoaError(.fileReadUnknown)
          }
        case "bookmark":
          let folder = URL(fileURLWithPath: argument, isDirectory: true)
          let data = try folder.bookmarkData(
            options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
            includingResourceValuesForKeys: nil, relativeTo: nil)
          result(data.base64EncodedString())
        case "restore":
          guard let data = Data(base64Encoded: argument) else { throw CocoaError(.fileReadCorruptFile) }
          var stale = false
          let folder = try URL(
            resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI],
            relativeTo: nil, bookmarkDataIsStale: &stale)
          if self.libraryFolders[folder.path] == nil {
            guard folder.startAccessingSecurityScopedResource() else {
              throw CocoaError(.fileReadNoPermission)
            }
            self.libraryFolders[folder.path] = folder
          }
          result(stale)
        case "release":
          if let folder = self.libraryFolders.removeValue(forKey: argument) {
            folder.stopAccessingSecurityScopedResource()
          }
          result(nil)
        default:
          result(FlutterMethodNotImplemented)
        }
      } catch {
        result(FlutterError(code: "folder_access", message: error.localizedDescription, details: nil))
      }
    }
    super.awakeFromNib()
  }

  deinit {
    for folder in libraryFolders.values {
      folder.stopAccessingSecurityScopedResource()
    }
  }
}
