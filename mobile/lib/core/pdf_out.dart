import 'package:flutter/foundation.dart';
import 'package:printing/printing.dart';

import 'platform.dart' as platform;

/// True where a PDF can only be handed over as a download (the web: the `printing` plugin's browser code needs
/// pdf.js from a CDN, an inline script and a blob frame, all blocked by the server's Content-Security-Policy).
bool get pdfIsDownload => kIsWeb;

/// Prints a finished PDF: the system print dialog in native builds, a download on the web.
Future<void> printPdf(Uint8List bytes, String name) async {
  if (pdfIsDownload) {
    await platform.saveFile(name.endsWith('.pdf') ? name : '$name.pdf', bytes, 'application/pdf');
  } else {
    await Printing.layoutPdf(name: name, onLayout: (_) async => bytes);
  }
}
