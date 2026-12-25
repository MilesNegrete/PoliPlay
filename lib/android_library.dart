import 'dart:io';

import 'package:flutter/services.dart';

class AndroidLibrary {
  static const _channel = MethodChannel('poliplay/android_library');

  static bool isContentUri(String? value) =>
      Platform.isAndroid && (value?.startsWith('content://') ?? false);

  static Future<String?> pickFolder(
    String? previousFolder, {
    bool reconnect = false,
  }) => _channel.invokeMethod<String>('pickFolder', {
    if (reconnect) 'reconnect': true,
    if (isContentUri(previousFolder)) 'initialUri': previousFolder,
  });

  static Future<Set<String>> unavailableFolders(List<String> folders) async =>
      (await _channel.invokeListMethod<String>('unavailableFolders', {
                'folders': folders,
              }) ??
              folders)
          .toSet();

  static Future<void> releaseFolder(String path) async {
    await _channel.invokeMethod<bool>('releaseFolder', {'uri': path});
  }

  static Future<
    List<({String uri, String name, String mimeType, String? folder})>
  >
  listFiles(String uri) async {
    final result = await _channel.invokeListMethod<Map<Object?, Object?>>(
      'listFiles',
      {'uri': uri},
    );
    return [
      for (final file in result ?? const [])
        (
          uri: file['uri'] as String,
          name: file['name'] as String,
          mimeType: file['mimeType'] as String,
          folder: file['folder'] as String?,
        ),
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  // A document can be reached through more than one persisted tree grant.
  static String documentKey(String source) {
    final uri = Uri.tryParse(source);
    if (uri?.scheme != 'content') return source;
    final segments = uri!.pathSegments;
    if (segments.length != 4 ||
        segments[0] != 'tree' ||
        segments[2] != 'document') {
      return source;
    }
    return Uri(
      scheme: 'content',
      userInfo: uri.userInfo,
      host: uri.host,
      pathSegments: ['document', segments[3]],
    ).toString();
  }

  static Future<String> localFile(
    String source, {
    bool temporary = false,
  }) async {
    if (!isContentUri(source)) return source;
    final path = await _channel.invokeMethod<String>('localFile', {
      'uri': source,
      'temporary': temporary,
    });
    if (path == null) {
      throw const FileSystemException('The file is unavailable.');
    }
    return path;
  }
}
