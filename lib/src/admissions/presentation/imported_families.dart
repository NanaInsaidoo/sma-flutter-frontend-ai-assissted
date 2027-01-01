import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../data/admissions_api_client.dart';
import 'family_confirmation.dart';

class ImportedFamilies extends StatefulWidget {
  const ImportedFamilies({super.key, required this.api, required this.school});
  final AdmissionsApiClient api;
  final String school;
  @override
  State<ImportedFamilies> createState() => _ImportedFamiliesState();
}

class _ImportedFamiliesState extends State<ImportedFamilies> {
  late Future<List<FamilyRecord>> families = widget.api.registerList(
    widget.school,
    'families',
  );
  String search = '';
  bool pendingOnly = false, busy = false;

  void refresh() {
    if (mounted) {
      setState(
        () => families = widget.api.registerList(widget.school, 'families'),
      );
    }
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await action();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.toString())));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<FamilyRecord> request(
    FamilyRecord family,
    String suffix, {
    String method = 'GET',
    FamilyRecord? body,
  }) => widget.api.registerRequest(
    widget.school,
    'families/${family['id']}$suffix',
    method: method,
    body: body,
  );

  Future<void> send(FamilyRecord family) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Send parent invitation?'),
        content: Text(
          'Send an SMS to +${family['phone']} for ${family['name']}. Print the school code and send it home in a sealed letter. A new invitation cancels the previous one.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Send invitation'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    await run(() async {
      final letter = await request(family, '/invite', method: 'POST');
      if (!mounted) return;
      refresh();
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (context) => _Letter(letter: letter),
      );
    });
  }

  Future<void> changePhone(FamilyRecord family) async {
    final phone = TextEditingController(), reason = TextEditingController();
    final change = await showDialog<FamilyRecord>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Correct guardian phone number'),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Verify the new number against the school’s records. Saving cancels the current invitation.',
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: phone,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Verified mobile number',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: reason,
                  decoration: const InputDecoration(
                    labelText: 'How was the number verified?',
                  ),
                  maxLength: 250,
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, {
              'phone': phone.text,
              'reason': reason.text,
            }),
            child: const Text('Save number'),
          ),
        ],
      ),
    );
    phone.dispose();
    reason.dispose();
    if (change == null || !mounted) return;
    await run(() async {
      await request(family, '/phone', method: 'PUT', body: change);
      refresh();
    });
  }

  Future<void> review(FamilyRecord family) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('Household review')),
          body: FamilyConfirmation(
            assisted: true,
            load: () => request(family, ''),
            save: (input) => request(family, '', method: 'PUT', body: input),
            resolve: (input) =>
                request(family, '/resolve', method: 'POST', body: input),
            onComplete: () => Navigator.of(context).pop(),
          ),
        ),
      ),
    );
    refresh();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Imported families'),
      actions: [
        IconButton(
          onPressed: refresh,
          icon: const Icon(Icons.refresh),
          tooltip: 'Refresh',
        ),
      ],
    ),
    body: FutureBuilder<List<FamilyRecord>>(
      future: families,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(child: Text(snapshot.error.toString()));
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final all = snapshot.data!;
        final visible = all
            .where(
              (f) =>
                  (!pendingOnly || f['confirmed'] != true) &&
                  [f['name'], f['reference'], f['phone']].any(
                    (v) => v.toString().toLowerCase().contains(
                      search.toLowerCase(),
                    ),
                  ),
            )
            .toList();
        return ListView(
          padding: const EdgeInsets.all(18),
          children: [
            if (busy) const LinearProgressIndicator(),
            Wrap(
              spacing: 14,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 370,
                  child: TextField(
                    onChanged: (value) => setState(() => search = value.trim()),
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'Search guardian, phone or ID',
                    ),
                  ),
                ),
                FilterChip(
                  selected: pendingOnly,
                  onSelected: (v) => setState(() => pendingOnly = v),
                  label: Text(
                    'Awaiting confirmation (${all.where((f) => f['confirmed'] != true).length})',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (visible.isEmpty) const Text('No matching imported families.'),
            for (final f in visible) card(f),
          ],
        );
      },
    ),
  );

  Widget card(FamilyRecord f) {
    final linked = f['linked'] == true;
    final status = f['invitation'];
    final invitation = linked
        ? 'Account linked'
        : switch (status) {
            'FAILED' => 'SMS delivery failed',
            'CODE_SENT' => 'Invitation sent',
            'VERIFIED' => 'Verified, awaiting account setup',
            'EXPIRED' => 'Invitation expired',
            'CANCELLED' => 'Invitation cancelled',
            'DISPUTED' => 'Check the guardian’s identity',
            _ => 'Invitation pending',
          };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${f['name']} · ${f['reference']}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text(
              '+${f['phone']} · ${f['children']} ${f['children'] == 1 ? 'student' : 'students'} · $invitation',
            ),
            Text(
              f['confirmed'] == true
                  ? 'Family confirmed'
                  : 'Awaiting confirmation',
            ),
            if (f['disputes'] != 0 || f['corrections'] != 0)
              Text(
                '${f['disputes']} balance queries · ${f['corrections']} corrections to review',
              ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  onPressed: busy ? null : () => review(f),
                  child: Text(
                    f['confirmed'] == true ? 'View details' : 'Help confirm',
                  ),
                ),
                if (!linked) ...[
                  FilledButton(
                    onPressed: busy ? null : () => send(f),
                    child: Text(
                      status == 'PENDING'
                          ? 'Send invitation'
                          : 'Send new invitation',
                    ),
                  ),
                  TextButton(
                    onPressed: busy ? null : () => changePhone(f),
                    child: const Text('Correct phone'),
                  ),
                  if (['CODE_SENT', 'VERIFIED', 'FAILED'].contains(status))
                    TextButton(
                      onPressed: busy
                          ? null
                          : () => run(() async {
                              await request(f, '/invite', method: 'DELETE');
                              refresh();
                            }),
                      child: const Text('Cancel invitation'),
                    ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Letter extends StatelessWidget {
  const _Letter({required this.letter});
  final FamilyRecord letter;
  Future<void> printLetter() async {
    final doc = pw.Document();
    final font = pw.Font.ttf(
      await rootBundle.load('assets/report_fonts/NotoSans-Regular.ttf'),
    );
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        theme: pw.ThemeData.withFont(base: font),
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              'SMA parent activation',
              style: const pw.TextStyle(fontSize: 23),
            ),
            pw.SizedBox(height: 20),
            pw.Text('For ${letter['guardian']} only'),
            pw.SizedBox(height: 22),
            pw.Text(
              'Open the invitation sent to your phone. Enter the SMS code, this school code and the date of birth of one of your children.',
            ),
            pw.SizedBox(height: 16),
            pw.Text(
              letter['paperCode'] as String,
              style: const pw.TextStyle(fontSize: 27, letterSpacing: 4),
            ),
            pw.SizedBox(height: 16),
            pw.Text(
              'Expires ${letter['expiresAt'].toString().replaceFirst('T', ' ').split('.').first}',
            ),
            pw.SizedBox(height: 18),
            pw.Text(
              'Keep this letter private. Contact the school office if you did not receive the SMS or need help.',
            ),
          ],
        ),
      ),
    );
    final bytes = await doc.save();
    await Printing.layoutPdf(
      name: 'Parent activation letter.pdf',
      onLayout: (_) => bytes,
    );
  }

  @override
  Widget build(BuildContext context) {
    final delivered = letter['deliveryStatus'] == 'SENT';
    final code = letter['paperCode'] as String?;
    return AlertDialog(
      title: Text(delivered ? 'Invitation sent' : 'SMS delivery failed'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${letter['guardian']} · ${letter['destination']}'),
            const SizedBox(height: 12),
            if (!delivered)
              const Text(
                'Check the number and SMS service before sending a new invitation.',
              ),
            if (code != null) ...[
              if (delivered)
                const Text(
                  'Print the letter now and give it to the guardian in a sealed envelope.',
                ),
              if (!delivered) const Text('Local test code only.'),
              SelectableText(
                code,
                style: Theme.of(context).textTheme.headlineMedium,
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
        if (delivered && code != null)
          FilledButton.icon(
            onPressed: printLetter,
            icon: const Icon(Icons.print_outlined),
            label: const Text('Print letter'),
          ),
      ],
    );
  }
}
