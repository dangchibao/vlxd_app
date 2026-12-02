import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:vlxd_app/ui/print_service.dart';

import 'print_layout_test.dart' show exampleInvoice;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('K80 is centered, with safe symmetric margins and measured height', () async {
    final shortOrder = exampleInvoice(count: 1);
    final longOrder = exampleInvoice(count: 8);
    final shortBefore = jsonEncode(shortOrder);
    final longBefore = jsonEncode(longOrder);
    final short = await PrintService.receipt80(shortOrder, '');
    final long = await PrintService.receipt80(longOrder, '');
    final f = short.format;
    expect(f.width / PdfPageFormat.mm, closeTo(80, .01));
    expect(f.marginLeft / PdfPageFormat.mm, closeTo(8, .01));
    expect(f.marginRight, f.marginLeft);
    expect(f.availableWidth / PdfPageFormat.mm, closeTo(64, .01));
    expect(f.marginTop / PdfPageFormat.mm, closeTo(3, .01));
    expect(f.marginBottom, f.marginTop);
    expect(f.height.isFinite, isTrue);
    expect(f.height / PdfPageFormat.mm, lessThan(210));
    expect(long.format.height, greaterThan(f.height));
    expect(ascii.decode(short.bytes.take(5).toList()), '%PDF-');
    expect(jsonEncode(shortOrder), shortBefore);
    expect(jsonEncode(longOrder), longBefore);
    if (Platform.environment['VLXD_PDF_PREVIEW'] == '1') {
      final dir = Directory('output/pdf')..createSync(recursive: true);
      await File('${dir.path}/k80-v84-short.pdf').writeAsBytes(short.bytes);
      await File('${dir.path}/k80-v84-long.pdf').writeAsBytes(long.bytes);
    }
  });
}
