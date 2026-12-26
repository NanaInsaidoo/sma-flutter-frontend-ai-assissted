// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use

import 'dart:html' as html;
import 'dart:typed_data';

const _documentWindowName = 'sma_document_preview';

void prepareDocumentWindow() {
  html.window.open('about:blank', _documentWindowName);
}

Future<void> openDocumentUrl(String url) async {
  html.window.open(url, _documentWindowName);
}

Future<void> downloadDocumentUrl(String url, String fileName) async {
  final anchor = html.AnchorElement(href: url)
    ..download = fileName
    ..style.display = 'none';
  html.document.body?.append(anchor);
  anchor.click();
  anchor.remove();
}

Future<void> openDocumentBytes(
  List<int> bytes,
  String contentType,
  String fileName,
) async {
  final blob = html.Blob([Uint8List.fromList(bytes)], contentType);
  final url = html.Url.createObjectUrlFromBlob(blob);
  html.window.open(url, _documentWindowName);
}

/// Reserves a preview tab while the user gesture is still active, then loads
/// the document. Close the reserved tab if the request or preview fails.
Future<void> loadAndOpenDocument(
  Future<List<int>> Function() loadBytes,
  String contentType,
  String fileName,
) async {
  final preview = html.window.open('about:blank', '_blank');
  String? objectUrl;
  try {
    final bytes = await loadBytes();
    if (bytes.isEmpty) {
      throw StateError('The document file is empty.');
    }
    if (preview.closed == true) {
      throw StateError('The preview tab was closed.');
    }
    final blob = html.Blob([Uint8List.fromList(bytes)], contentType);
    objectUrl = html.Url.createObjectUrlFromBlob(blob);
    // Navigate the exact tab opened by the click, even if the request has taken
    // long enough for the browser's transient user activation to expire.
    preview.location.href = objectUrl;
  } catch (_) {
    if (objectUrl != null) html.Url.revokeObjectUrl(objectUrl);
    if (preview.closed != true) preview.close();
    rethrow;
  }
}
