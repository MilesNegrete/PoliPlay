import 'package:media_kit/media_kit.dart';

/// True for files PoliPlay already has locally, including Android document URIs.
bool isLocalMediaPath(String path) {
  final uri = Uri.tryParse(path);
  if (uri == null || !uri.hasScheme) return true;
  return uri.scheme == 'file' || uri.scheme == 'content' || uri.scheme == 'fd';
}

/// mpv defaults from media_kit write a disk cache and keep extra demuxer work
/// that local files do not need. Drop late frames at the video output so a
/// slow decode does not stall the rest of playback.
Future<void> configureLocalPlayback(Player player, String path) async {
  final platform = player.platform;
  if (platform is! NativePlayer) return;
  if (!isLocalMediaPath(path)) return;
  try {
    await platform.setProperty('cache', 'no');
    await platform.setProperty('cache-on-disk', 'no');
    await platform.setProperty('hr-seek-framedrop', 'yes');
    await platform.setProperty('framedrop', 'vo');
  } catch (_) {
    // Playback can continue with the backend defaults.
  }
}
