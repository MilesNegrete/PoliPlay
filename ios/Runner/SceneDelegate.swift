import Flutter
import UIKit
import UniformTypeIdentifiers

class SceneDelegate: FlutterSceneDelegate {
  private static var pending: [String: String]?
  private static var channel: FlutterMethodChannel?

  private static var hingeChannel: FlutterMethodChannel?
  private static var partial = false
  static func registerFiles(_ messenger: FlutterBinaryMessenger) {
    hingeChannel = FlutterMethodChannel(name: "poliplay/hinge", binaryMessenger: messenger)
    hingeChannel?.setMethodCallHandler { _, result in result(partial) }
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
    #if compiler(>=6.3)
    if #available(iOS 27.1, *), let view = window?.rootViewController?.view {
      view.addInteraction(UIHingeInteraction { _, update in
        let partial = update.hinge?.status == .partiallyOpen
        if partial != Self.partial {
          Self.partial = partial
          Self.hingeChannel?.invokeMethod("pose", arguments: partial)
        }
      })
    }
    #endif
    _ = receive(connectionOptions.urlContexts)
  }

  override func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
    if !receive(contexts) { super.scene(scene, openURLContexts: contexts) }
  }
}
