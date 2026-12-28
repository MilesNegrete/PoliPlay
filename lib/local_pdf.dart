import 'dart:io';

import 'package:pdfrx/pdfrx.dart';

class LocalPdf extends PdfDocumentRefFile {
  LocalPdf(super.file);
  @override
  Future<PdfDocument> loadDocument(
    void Function(int, [int?]) progressCallback,
  ) async {
    try {
      if (await File(file).length() == 0) {
        throw const PdfException('This PDF is empty.');
      }
      return await super.loadDocument(progressCallback);
    } on FileSystemException {
      throw const PdfException('Check file access and try again.');
    } on PdfException {
      return openWithDart();
    }
  }

  Future<PdfDocument> openWithDart() async {
    final input = File(file).openSync();
    try {
      final size = input.lengthSync();
      if (size == 0) throw const PdfException('This PDF is empty.');
      await pdfrxFlutterInitialize();
      return await PdfDocument.openCustom(
        sourceName: file,
        fileSize: size,
        read: (buffer, position, count) {
          input.setPositionSync(position);
          return input.readIntoSync(buffer, 0, count);
        },
        onDispose: input.closeSync,
      );
    } catch (_) {
      input.closeSync();
      rethrow;
    }
  }
}
