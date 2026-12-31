import Flutter
import UIKit
import AVFoundation
import AVKit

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
    #if targetEnvironment(simulator)
    let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "PoliPlayVideo")!
    registrar.register(SimulatorVideoFactory(registrar.messenger()), withId: "poliplay/video")
    #endif
    let audio = MacAudioPlayer()
    FlutterMethodChannel(
      name: "poliplay/ios_music",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    ).setMethodCallHandler { call, result in
      if call.method == "prepareVideo" || call.method == "play" || call.method == "open" {
        do {
          let session = AVAudioSession.sharedInstance()
          try session.setCategory(.playback)
          try session.setActive(true)
        } catch {
          result(FlutterError(code: "audio_session", message: error.localizedDescription, details: nil))
          return
        }
      }
      if call.method == "prepareVideo" {
        #if targetEnvironment(simulator)
        result(true)
        #else
        result(false)
        #endif
        return
      }
      audio.handle(call.method, call.arguments as? [String: Any] ?? [:]) { response in
        switch response {
        case .success(let state): result(state)
        case .failure(let error):
          result(FlutterError(code: "playback", message: error.localizedDescription, details: nil))
        }
      }
    }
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

#if targetEnvironment(simulator)
// The bundled simulator libmpv has no audio output driver.
private final class SimulatorVideoFactory: NSObject, FlutterPlatformViewFactory {
  let messenger: FlutterBinaryMessenger
  init(_ messenger: FlutterBinaryMessenger) { self.messenger = messenger }
  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }
  func create(withFrame frame: CGRect, viewIdentifier id: Int64, arguments args: Any?) -> FlutterPlatformView {
    SimulatorVideo(frame, id, args as! [String: Any], messenger)
  }
}

private final class SimulatorVideo: NSObject, FlutterPlatformView {
  private let controller = AVPlayerViewController()
  private let player: AVPlayer
  private let channel: FlutterMethodChannel
  private var observer: Any?
  private var status: NSKeyValueObservation?

  init(_ frame: CGRect, _ id: Int64, _ args: [String: Any], _ messenger: FlutterBinaryMessenger) {
    player = AVPlayer(url: URL(fileURLWithPath: args["path"] as! String))
    player.automaticallyWaitsToMinimizeStalling = false
    channel = FlutterMethodChannel(name: "poliplay/video/\(id)", binaryMessenger: messenger)
    super.init()
    controller.view.frame = frame
    controller.player = player
    controller.allowsPictureInPicturePlayback = false
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(FlutterError(code: "gone", message: "Video player closed", details: nil))
        return
      }
      if call.method == "seek" {
        let ms = (call.arguments as? NSNumber)?.int64Value ?? 0
        self.player.seek(to: CMTime(value: ms, timescale: 1000))
        result(nil)
        return
      }
      result(FlutterMethodNotImplemented)
    }
    let offset = (args["offset"] as? NSNumber)?.int64Value ?? 0
    status = player.currentItem?.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
      DispatchQueue.main.async {
        guard let self, let item = self.player.currentItem else { return }
        if item.status == .failed {
          self.channel.invokeMethod("error", arguments: item.error?.localizedDescription ?? "Playback failed")
        } else if item.status == .readyToPlay {
          if args["audioOnly"] as? Bool == true {
            for track in item.tracks where track.assetTrack?.mediaType == .video { track.isEnabled = false }
          }
          if offset > 0 { self.player.seek(to: CMTime(value: offset, timescale: 1000)) }
          self.player.play()
        }
      }
    }
    observer = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 1, preferredTimescale: 1000), queue: .main) { [weak self] time in
      guard let self, time.isNumeric, time.seconds > 0 else { return }
      let done = time >= (self.player.currentItem?.duration ?? .positiveInfinity)
      self.channel.invokeMethod("position", arguments: done ? 0 : Int64(time.seconds * 1000))
    }
  }
  func view() -> UIView { controller.view }
  deinit {
    channel.setMethodCallHandler(nil)
    player.pause()
    if let observer { player.removeTimeObserver(observer) }
  }
}
#endif
