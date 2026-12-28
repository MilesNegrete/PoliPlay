import 'dart:io';

import 'package:pdfrx/pdfrx.dart';

class LocalPdf extends PdfDocumentRefFile {
  LocalPdf(super.file);

  @override
  Future<PdfDocument> loadDocument(
    PdfDocumentLoaderProgressCallback progressCallback,
  ) async {
    try {
      return await super.loadDocument(progressCallback);
    } on PdfException catch (error) {
      // Only retry FPDF_ERR_FILE. Leave format and password errors intact.
      if (error.errorCode != 2) rethrow;
      return openWithDart();
    }
  }

  Future<PdfDocument> openWithDart() async {
    try {
      final handle = await File(file).open();
      var closed = false;
      void close() {
        if (closed) return;
        closed = true;
        handle.closeSync();
      }

      try {
        final size = await handle.length();
        if (size == 0) {
          throw const PdfException('The file is empty. Download it again.');
        }
        return await PdfDocument.openCustom(
          sourceName: 'file%$file',
          fileSize: size,
          useProgressiveLoading: useProgressiveLoading,
          read: (buffer, position, count) async {
            await handle.setPosition(position);
            return handle.readInto(buffer, 0, count);
          },
          onDispose: close,
        );
      } catch (_) {
        close();
        rethrow;
      }
    } on FileSystemException {
      throw const PdfException(
        'Check that the file is available and PoliPlay has access to its folder.',
      );
    }
  }
}
