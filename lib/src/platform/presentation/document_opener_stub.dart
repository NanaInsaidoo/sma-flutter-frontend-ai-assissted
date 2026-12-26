void prepareDocumentWindow() {}

Future<void> openDocumentUrl(String url) async {
  throw UnsupportedError('Document preview is currently available on web.');
}

Future<void> downloadDocumentUrl(String url, String fileName) async {
  throw UnsupportedError('Document download is currently available on web.');
}

Future<void> openDocumentBytes(
  List<int> bytes,
  String contentType,
  String fileName,
) async {
  throw UnsupportedError('Document preview is currently available on web.');
}

Future<void> loadAndOpenDocument(
  Future<List<int>> Function() loadBytes,
  String contentType,
  String fileName,
) async {
  final bytes = await loadBytes();
  await openDocumentBytes(bytes, contentType, fileName);
}
