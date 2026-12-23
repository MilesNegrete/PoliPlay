import Flutter
import UIKit
import UniformTypeIdentifiers

class SceneDelegate: FlutterSceneDelegate {
  private static var pending: [String: String]?
  private static var channel: FlutterMethodChannel?

  static func registerFiles(_ messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "poliplay/open", binaryMessenger: messenger)
    channel?.setMethodCallHandler { _, result in
      let file = pending
      pending = nil
      result(file)
    }
  }

  private func receive(_ contexts: Set<UIOpenURLContext>) -> Bool {
    guard let url = contexts.first?.url, url.isFileURL,
          let type = UTType(filenameExtension: url.pathExtension),
          type.conforms(to: .movie) || type.conforms(to: .audio) else { return false }
    Self.pending = ["name": url.lastPathComponent, "path": url.path,
                    "type": type.conforms(to: .movie) ? "video" : "audio"]
    Self.channel?.invokeMethod("available", arguments: nil)
    return true
  }

  override func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
                      options connectionOptions: UIScene.ConnectionOptions) {
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    _ = receive(connectionOptions.urlContexts)
  }

  override func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
    if !receive(contexts) { super.scene(scene, openURLContexts: contexts) }
  }
}
