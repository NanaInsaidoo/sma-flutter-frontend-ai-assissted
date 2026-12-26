import 'dart:convert';

import 'package:flutter/material.dart';

import '../../platform/presentation/document_opener.dart';
import '../data/finance_api_client.dart';

class AccountFileLink extends StatelessWidget {
  const AccountFileLink({
    super.key,
    required this.file,
    required this.schoolId,
    required this.api,
  });

  final Map<String, dynamic> file;
  final String schoolId;
  final FinanceApiClient api;

  @override
  Widget build(BuildContext context) => FinanceFileLink(
    api: api,
    path:
        '/api/schools/$schoolId/finance/register/accounts/'
        "${file['accountId']}/files/${file['id']}",
    mimeType: file['mimeType'],
    fileName: file['fileName'],
  );
}

class FinanceFileLink extends StatefulWidget {
  const FinanceFileLink({
    super.key,
    required this.api,
    required this.path,
    required this.fileName,
    required this.mimeType,
    this.label,
  });
  final FinanceApiClient api;
  final String path;
  final String fileName;
  final String mimeType;
  final String? label;

  @override
  State<FinanceFileLink> createState() => _FinanceFileLinkState();
}

class _FinanceFileLinkState extends State<FinanceFileLink> {
  bool _opening = false;

  Future<void> _open() async {
    if (_opening) return;
    setState(() => _opening = true);
    try {
      await loadAndOpenDocument(
        () async => base64Decode(await widget.api.get(widget.path) as String),
        widget.mimeType,
        widget.fileName,
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is FinanceApiException
                  ? error.message
                  : 'Could not open this file.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) => TextButton.icon(
    onPressed: _opening ? null : _open,
    icon: const Icon(Icons.attach_file),
    label: Text(
      widget.label ?? widget.fileName,
      overflow: TextOverflow.ellipsis,
    ),
  );
}
