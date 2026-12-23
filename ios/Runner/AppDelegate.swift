import Flutter
import UIKit
import AVFoundation

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    SceneDelegate.registerFiles(engineBridge.applicationRegistrar.messenger())
    FlutterEventChannel(
      name: "poliplay/reader_keys",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    ).setStreamHandler(ReaderVolumeObserver())
  }
}

// iOS exposes output changes, not raw volume key events. Leave volume untouched.
private final class ReaderVolumeObserver: NSObject, FlutterStreamHandler {
  private var observation: NSKeyValueObservation?
  private let session = AVAudioSession.sharedInstance()
  private var previousCategory: AVAudioSession.Category?
  private var previousOptions: AVAudioSession.CategoryOptions = []

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    do {
      previousCategory = session.category
      previousOptions = session.categoryOptions
      try session.setCategory(.ambient)
      try session.setActive(true)
      observation = session.observe(\.outputVolume, options: [.old, .new]) { [weak self] _, change in
        guard let old = change.oldValue, let new = change.newValue, old != new else { return }
        DispatchQueue.main.async {
          guard self?.observation != nil, UIApplication.shared.applicationState == .active else { return }
          events(new < old ? 1 : -1)
        }
      }
    } catch {
      stop()
      events(FlutterError(code: "audio_session", message: error.localizedDescription, details: nil))
    }
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    stop()
    return nil
  }

  private func stop() {
    observation?.invalidate()
    observation = nil
    if let category = previousCategory {
      try? session.setActive(false, options: .notifyOthersOnDeactivation)
      try? session.setCategory(category, options: previousOptions)
      previousCategory = nil
    }
  }
}
