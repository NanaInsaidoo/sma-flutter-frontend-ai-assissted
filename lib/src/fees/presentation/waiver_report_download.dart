import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

import '../../assessments/presentation/report_pdf_download.dart';

Future<bool> saveWaiverReportFile(String fileName, Uint8List contents) async {
  if (kIsWeb && fileName.endsWith('.pdf')) {
    if (await downloadReportPdf(fileName, contents)) return true;
  }
  final savedPath = await FilePicker.saveFile(
    dialogTitle: 'Save discount report',
    fileName: fileName,
    type: FileType.custom,
    allowedExtensions: [fileName.split('.').last],
    bytes: contents,
  );
  return kIsWeb || savedPath != null;
}

Uint8List waiverReportCsvBytes(String contents) =>
    Uint8List.fromList(utf8.encode('\uFEFF$contents'));

Future<bool> saveWaiverReportCsv(String fileName, String contents) =>
    saveWaiverReportFile(fileName, waiverReportCsvBytes(contents));
