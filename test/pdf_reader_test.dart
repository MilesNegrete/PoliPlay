import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:poliplay/book_cover.dart';
import 'package:poliplay/pdf_reader_page.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';

import 'package:poliplay/local_pdf.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('two-page navigation pairs pages and handles an odd final page', () {
    expect(pdfSpread(1, 5, paired: true), (first: 1, last: 2));
    expect(pdfSpread(2, 5, paired: true), (first: 1, last: 2));
    expect(pdfSpread(4, 4, paired: true), (first: 3, last: 4));
    expect(pdfSpread(5, 5, paired: true), (first: 5, last: 5));
    expect(pdfSpread(2, 5, paired: false), (first: 2, last: 2));
  });

  test('PDF presets adapt to the viewport and preserve fixed scales', () {
    const page = Size(600, 1000);
    const portrait = Size(480, 700);
    const landscape = Size(700, 480);
    expect(PdfZoom.auto.scale(portrait, page), 0.8);
    expect(PdfZoom.auto.scale(landscape, page), 0.48);
    expect(PdfZoom.screen.scale(portrait, page), 0.7);
    expect(PdfZoom.width.scale(landscape, page), 700 / 600);
    expect(PdfZoom.height.scale(portrait, page), 0.7);
    expect(PdfZoom.actual.scale(landscape, page), 1);
    expect(PdfZoom.large.scale(portrait, page), 1.5);
    expect(PdfZoom.doubleSize.scale(landscape, page), 2);
  });

  test('render a local PDF page with the native reader', () async {
    final folder = await Directory.systemTemp.createTemp();
    addTearDown(() => folder.delete(recursive: true));
    Pdfrx.cacheDirectoryPath = folder.path;
    await pdfrxFlutterInitialize();
    final pdf = StringBuffer('%PDF-1.4\n');
    final offsets = <int>[];
    const stream = '0 0 0 rg 10 10 40 40 re f\n';
    for (final obj in [
      '<< /Type /Catalog /Pages 2 0 R >>',
      '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
      '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 100 100] /Resources << >> /Contents 4 0 R >>',
      '<< /Length ${stream.length} >>\nstream\n${stream}endstream',
    ]) {
      offsets.add(pdf.length);
      pdf.writeln('${offsets.length} 0 obj\n$obj\nendobj');
    }
    // Exercise random access above pdfrx’s 1 MiB in-memory threshold.
    pdf.write('% padding\n' * 110000);
    final xref = pdf.length;
    pdf.writeln('xref\n0 5\n0000000000 65535 f ');
    for (final offset in offsets) {
      pdf.writeln('${offset.toString().padLeft(10, "0")} 00000 n ');
    }
    pdf.writeln('trailer\n<< /Size 5 /Root 1 0 R >>\nstartxref\n$xref\n%%EOF');
    final file = await File('${folder.path}/Résumé #1 (50%).pdf')
        .writeAsBytes(ascii.encode(pdf.toString()));
    final doc = await LocalPdf(file.path).loadDocument((_, [total]) {});
    final fallback = await LocalPdf(file.path).openWithDart();
    addTearDown(fallback.dispose);
    final retryImage = await fallback.pages.single.render();
    expect(retryImage?.width, 100);
    retryImage?.dispose();
    addTearDown(doc.dispose);
    final image = await doc.pages.single.render();
    expect(image?.width, 100);
    expect(image!.pixels.toSet().length, greaterThan(1));
    image.dispose();
    final cover = await pdfPageCover(doc.pages.single);
    expect(cover, isNotNull);
    expect(cover!.length, greaterThan(8));
  });
  test('missing and empty PDFs explain how to recover', () async {
    final folder = await Directory.systemTemp.createTemp();
    addTearDown(() => folder.delete(recursive: true));
    Pdfrx.cacheDirectoryPath = folder.path;
    final file = File('${folder.path}/missing.pdf');
    final ref = LocalPdf(file.path);
    await expectLater(
      ref.loadDocument((_, [total]) {}),
      throwsA(
        isA<PdfException>().having(
          (e) => e.message,
          'message',
          contains('access'),
        ),
      ),
    );
    await file.create();
    await expectLater(
      ref.openWithDart(),
      throwsA(
        isA<PdfException>().having(
          (e) => e.message,
          'message',
          contains('empty'),
        ),
      ),
    );
  });
}
