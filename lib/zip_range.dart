import 'dart:io';
import 'dart:typed_data';

typedef RangeRead = Future<Uint8List> Function(int offset, int length);

Future<Uint8List> readFileRange(String path, int offset, int length) async {
  final file = await File(path).open();
  try {
    await file.setPosition(offset);
    return await file.read(length);
  } finally {
    await file.close();
  }
}

Future<Map<String, Uint8List>> zipReadFiles(
  RangeRead read,
  int size,
  bool Function(String name) want,
) async {
  if (size < 22) return {};
  final tailLength = size < 65557 ? size : 65557;
  final tail = await read(size - tailLength, tailLength);
  final eocd = _findEocd(tail);
  if (eocd < 0) return {};
  final data = ByteData.sublistView(tail);
  final entries = data.getUint16(eocd + 10, Endian.little);
  final directorySize = data.getUint32(eocd + 12, Endian.little);
  final directoryOffset = data.getUint32(eocd + 16, Endian.little);
  if (directoryOffset == 0xffffffff ||
      directorySize == 0xffffffff ||
      directoryOffset + directorySize > size) {
    return {};
  }
  final directory = await read(directoryOffset, directorySize);
  final view = ByteData.sublistView(directory);
  final found = <String, Uint8List>{};
  var offset = 0;
  for (var i = 0; i < entries && offset + 46 <= directory.length; i++) {
    if (view.getUint32(offset, Endian.little) != 0x02014b50) break;
    final method = view.getUint16(offset + 10, Endian.little);
    final compressed = view.getUint32(offset + 20, Endian.little);
    final nameLength = view.getUint16(offset + 28, Endian.little);
    final extraLength = view.getUint16(offset + 30, Endian.little);
    final commentLength = view.getUint16(offset + 32, Endian.little);
    final localOffset = view.getUint32(offset + 42, Endian.little);
    final nameStart = offset + 46;
    final nameEnd = nameStart + nameLength;
    if (nameEnd > directory.length) break;
    final name = String.fromCharCodes(directory.sublist(nameStart, nameEnd));
    offset = nameEnd + extraLength + commentLength;
    if (!want(name) ||
        compressed == 0xffffffff ||
        localOffset == 0xffffffff ||
        compressed > 8 * 1024 * 1024) {
      continue;
    }
    final local = await read(localOffset, 30);
    if (local.length < 30) continue;
    final localView = ByteData.sublistView(local);
    if (localView.getUint32(0, Endian.little) != 0x04034b50) continue;
    final localName = localView.getUint16(26, Endian.little);
    final localExtra = localView.getUint16(28, Endian.little);
    final dataOffset = localOffset + 30 + localName + localExtra;
    if (dataOffset + compressed > size) continue;
    final payload = compressed == 0
        ? Uint8List(0)
        : await read(dataOffset, compressed);
    found[name] = method == 0
        ? payload
        : method == 8
        ? Uint8List.fromList(ZLibDecoder(raw: true).convert(payload))
        : payload;
  }
  return found;
}

int _findEocd(Uint8List tail) {
  for (var i = tail.length - 22; i >= 0; i--) {
    if (tail[i] == 0x50 &&
        tail[i + 1] == 0x4b &&
        tail[i + 2] == 0x05 &&
        tail[i + 3] == 0x06) {
      return i;
    }
  }
  return -1;
}
