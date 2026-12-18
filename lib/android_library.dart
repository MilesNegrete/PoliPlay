import 'dart:io';

import 'package:flutter/services.dart';

class AndroidLibrary {
  static const _channel = MethodChannel('poliplay/android_library');

  static bool isContentUri(String? value) =>
      Platform.isAndroid && (value?.startsWith('content://') ?? false);

  static Future<String?> pickFolder(String? previousFolder) =>
      _channel.invokeMethod<String>('pickFolder', {
        if (isContentUri(previousFolder)) 'initialUri': previousFolder,
      });

  static Future<List<({String uri, String name})>> listFiles(String uri) async {
    final result = await _channel.invokeListMethod<Map<Object?, Object?>>(
      'listFiles',
      {'uri': uri},
    );
    return [
      for (final file in result ?? const [])
        (uri: file['uri'] as String, name: file['name'] as String),
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  static Future<String> localFile(String source, {bool temporary = false}) async {
    if (!isContentUri(source)) return source;
    final path = await _channel.invokeMethod<String>('localFile', {
      'uri': source,
      'temporary': temporary,
    });
    if (path == null) throw const FileSystemException('The file is unavailable.');
    return path;
  }
}
