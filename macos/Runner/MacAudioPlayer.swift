#if os(iOS)
import Flutter
#else
import AppKit
import FlutterMacOS
#endif
import AVFoundation

// One local transport shared by the music queue and audiobook controller.
final class MacAudioPlayer {
  typealias Reply = (Result<[String: Any], Error>) -> Void
  var refresh: (() -> Void)?
  private let player = AVPlayer()
  private var path = ""
  private var speed: Float = 1
  private var ended = false
  private var loop = false
  private var endObserver: NSObjectProtocol?
  private var statusObserver: NSKeyValueObservation?

  private func milliseconds(_ time: CMTime) -> Int64 {
    time.isNumeric ? CMTimeConvertScale(time, timescale: 1000, method: .roundHalfAwayFromZero).value : 0
  }

  private func state() -> [String: Any] {
    guard let item = player.currentItem else { return [:] }
    var data: [String: Any] = [
      "path": path, "position": milliseconds(player.currentTime()),
      "duration": milliseconds(item.duration), "playing": player.rate != 0 && !ended,
      "ended": ended, "loading": item.status == .unknown,
      "seekable": item.status == .readyToPlay, "volume": Double(player.volume),
      "muted": player.isMuted, "loop": loop,
    ]
    if item.status == .failed {
      data["error"] = item.error?.localizedDescription ?? "Unable to play this recording."
    }
    return data
  }

  private func stop() {
    if let observer = endObserver { NotificationCenter.default.removeObserver(observer) }
    endObserver = nil
    statusObserver = nil
    player.pause()
    player.replaceCurrentItem(with: nil)
    ended = false
    path = ""
  }

  private func play() {
    if ended {
      ended = false
      player.seek(to: .zero)
    }
    player.playImmediately(atRate: speed)
  }

  private func open(_ source: String) {
    stop()
    path = source
    let item = AVPlayerItem(url: URL(fileURLWithPath: source))
    item.audioTimePitchAlgorithm = .timeDomain
    player.replaceCurrentItem(with: item)
    statusObserver = item.observe(\.status, options: [.new]) { [weak self] item, _ in
      DispatchQueue.main.async {
        guard let self = self, self.player.currentItem === item else { return }
        self.refresh?()
      }
    }
    endObserver = NotificationCenter.default.addObserver(
      forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main
    ) { [weak self, weak item] _ in
      guard let self = self, let item = item, self.player.currentItem === item else { return }
      self.ended = true
      if self.loop { self.play() }
      self.refresh?()
    }
  }

  func handle(_ method: String, _ args: [String: Any], reply: @escaping Reply) {
    if method == "open" || method == "settings" {
      player.volume = (args["volume"] as? NSNumber)?.floatValue ?? 1
      player.isMuted = args["muted"] as? Bool ?? false
      loop = args["loop"] as? Bool ?? false
    }
    switch method {
    #if os(macOS)
    case "artwork":
      guard let source = args["path"] as? String else { reply(.success([:])); return }
      DispatchQueue.global(qos: .utility).async {
        let url = URL(fileURLWithPath: source)
        let asset = AVURLAsset(url: url)
        var data: Data?
        if args["kind"] as? String == "video" {
          let generator = AVAssetImageGenerator(asset: asset)
          generator.maximumSize = CGSize(width: 384, height: 240)
          generator.appliesPreferredTrackTransform = true
          if let frame = try? generator.copyCGImage(at: .zero, actualTime: nil) {
            data = NSBitmapImageRep(cgImage: frame).representation(using: .jpeg, properties: [:])
          }
        } else if args["kind"] as? String == "pdf" {
          data = NSImage(contentsOf: url)?.tiffRepresentation.flatMap { NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) }
        } else {
          data = asset.commonMetadata.first { $0.commonKey == .commonKeyArtwork }?.dataValue
        }
        let bytes = data ?? Data()
        DispatchQueue.main.async { reply(.success(["bytes": FlutterStandardTypedData(bytes: bytes)])) }
      }
      return
    #endif
    case "tags", "open":
      guard let source = args["path"] as? String else {
        reply(.failure(CocoaError(.fileReadInvalidFileName)))
        return
      }
      if method == "tags" {
        let asset = AVURLAsset(url: URL(fileURLWithPath: source))
        Task { @MainActor in
          do {
            let duration = try await asset.load(.duration)
            reply(.success(["duration": milliseconds(duration)]))
          } catch { reply(.failure(error)) }
        }
        return
      }
      speed = (args["speed"] as? NSNumber)?.floatValue ?? 1
      open(source)
      if args["restore"] as? Bool != true { play() }
    case "speed":
      speed = (args["speed"] as? NSNumber)?.floatValue ?? 1
      if player.rate != 0 { player.rate = speed }
    case "play": play()
    case "pause": player.pause()
    case "stop": stop()
    case "seek":
      let position = (args["position"] as? NSNumber)?.int64Value ?? 0
      ended = false
      player.seek(to: CMTime(value: position, timescale: 1000),
                  toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
        DispatchQueue.main.async { reply(.success(self?.state() ?? [:])) }
      }
      return
    case "settings", "state": break
    default: reply(.failure(CocoaError(.featureUnsupported))); return
    }
    reply(.success(state()))
  }

  deinit { stop() }
}
