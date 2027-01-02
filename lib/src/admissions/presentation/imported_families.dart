import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../data/admissions_api_client.dart';
import '../../theme/app_theme.dart';
import 'family_confirmation.dart';
import '../../common/impersonation_bar.dart';
import 'household_assistance.dart';

typedef OpenProfileHousehold =
    Future<void> Function(
      BuildContext context,
      FamilyRecord family,
      bool assist,
    );

class ImportedFamilies extends StatefulWidget {
  const ImportedFamilies({
    super.key,
    required this.api,
    required this.school,
    this.importedOnly = true,
    this.onOpenHousehold,
  });
  final OpenProfileHousehold? onOpenHousehold;
  static const title = 'Family onboarding';
  static const allTitle = 'Household profiles';
  final AdmissionsApiClient api;
  final String school;
  final bool importedOnly;
  @override
  State<ImportedFamilies> createState() => _ImportedFamiliesState();
}

class _ImportedFamiliesState extends State<ImportedFamilies> {
  late Future<List<FamilyRecord>> families = fetch();
  String search = '';
  bool pendingOnly = false;
  Future<List<FamilyRecord>> fetch() => widget.api.registerList(
    widget.school,
    widget.importedOnly ? 'households?importedOnly=true' : 'households',
  );
  void refresh() {
    if (!mounted) return;
    final updated = fetch();
    setState(() {
      families = updated;
    });
  }

  Future<void> open(FamilyRecord family, bool assist) async {
    await widget.onOpenHousehold?.call(context, family, assist);
    refresh();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.importedOnly
            ? ImportedFamilies.title
            : ImportedFamilies.allTitle,
      ),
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
                  [
                    f['name'],
                    f['householdName'],
                    f['reference'],
                    f['id'],
                    f['publicId'],
                    f['phone'],
                  ].whereType<String>().any(
                    (v) => v.toLowerCase().replaceAll('-', '').contains(search),
                  ),
            )
            .toList();
        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1460),
            child: LayoutBuilder(
              builder: (context, box) {
                final compact = box.maxWidth < 1090;
                return ListView.builder(
                  padding: EdgeInsets.all(box.maxWidth < 650 ? 12 : 26),
                  itemCount: visible.length + 1,
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Wrap(
                            spacing: 14,
                            runSpacing: 10,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              SizedBox(
                                width: 370,
                                child: TextField(
                                  onChanged: (value) => setState(
                                    () => search = value
                                        .trim()
                                        .toLowerCase()
                                        .replaceAll('-', ''),
                                  ),
                                  decoration: const InputDecoration(
                                    prefixIcon: Icon(Icons.search),
                                    hintText: 'Search guardian, phone or ID',
                                  ),
                                ),
                              ),
                              if (widget.importedOnly)
                                FilterChip(
                                  selected: pendingOnly,
                                  onSelected: (v) =>
                                      setState(() => pendingOnly = v),
                                  label: Text(
                                    "Awaiting confirmation (${all.where((f) => f['confirmed'] != true).length})",
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 18),
                          if (snapshot.connectionState ==
                              ConnectionState.waiting)
                            const LinearProgressIndicator(),
                          if (visible.isEmpty)
                            const Text('No matching families.')
                          else if (!compact)
                            const _HouseholdProgressRow(),
                        ],
                      );
                    }
                    final f = visible[index - 1];
                    return _HouseholdProgressRow(
                      family: f,
                      compact: compact,
                      showConfirmation: widget.importedOnly,
                      onView: widget.onOpenHousehold == null
                          ? null
                          : () => open(f, false),
                      onAssist: widget.onOpenHousehold == null
                          ? null
                          : () => open(f, true),
                    );
                  },
                );
              },
            ),
          ),
        );
      },
    ),
  );
}

class _HouseholdProgressRow extends StatelessWidget {
  const _HouseholdProgressRow({
    this.family,
    this.onView,
    this.onAssist,
    this.compact = false,
    this.showConfirmation = false,
  });
  final FamilyRecord? family;
  final VoidCallback? onView, onAssist;
  final bool compact, showConfirmation;
  static const headings = [
    'Primary guardian',
    'Guardian profile',
    'Children’s profiles',
    'Portal access',
    'Last login',
    'Action',
  ];
  static const widths = [26, 15, 15, 19, 13, 21];

  @override
  Widget build(BuildContext context) {
    final f = family;
    final name = (f?['name'] ?? '').toString();
    final count = f?['children'] ?? 0;
    final cells = f == null
        ? [
            for (final heading in headings)
              Text(
                heading,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.muted,
                ),
              ),
          ]
        : <Widget>[
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: AppColors.greenSoft,
                  foregroundColor: AppColors.green,
                  child: Text(
                    name
                        .split(' ')
                        .where((s) => s.isNotEmpty)
                        .take(2)
                        .map((s) => s.characters.first)
                        .join()
                        .toUpperCase(),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        "$count ${count == 1 ? 'child' : 'children'}",
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppColors.muted,
                        ),
                      ),
                      if (showConfirmation)
                        Text(
                          f['confirmed'] == true
                              ? 'Family confirmed'
                              : 'Awaiting confirmation',
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.muted,
                          ),
                        ),
                      if ((f['disputes'] ?? 0) > 0 ||
                          (f['corrections'] ?? 0) > 0)
                        Text(
                          "${f['disputes']} balance queries · ${f['corrections']} corrections to review",
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.amber,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            ProfileCompletion(f['guardianComplete'] == true),
            if (count == 0)
              const Text('—')
            else
              ProfileCompletion(f['childrenComplete'] == true),
            Align(
              alignment: Alignment.centerLeft,
              child: PortalStage(f['portalStatus']),
            ),
            Text(lastPortalLogin(context, f)),
            if (SchoolAdminImpersonationScope.active(context))
              const SizedBox.shrink()
            else
              OutlinedButton.icon(
                key: ValueKey("impersonate-parent-${f['householdId']}"),
                onPressed:
                    const {
                      'INACTIVE',
                      'SUSPENDED',
                      'BLOCKED',
                      'APPROVAL_PENDING',
                      'CHECK_ACCESS',
                      'SETUP_PENDING',
                    }.contains(f['portalStatus'])
                    ? null
                    : onAssist,
                icon: const Icon(Icons.manage_accounts_outlined, size: 18),
                label: const Text('Impersonate parent'),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
              ),
          ];
    return Padding(
      padding: EdgeInsets.only(bottom: compact ? 12 : 0),
      child: Material(
        color: f == null ? const Color(0xFFF6F9FA) : Colors.white,
        shape: compact
            ? RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: const BorderSide(color: AppColors.border),
              )
            : const Border(bottom: BorderSide(color: AppColors.border)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onView,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: 16,
              vertical: f == null ? 13 : 18,
            ),
            child: compact
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      cells.first,
                      const Divider(height: 22),
                      for (int i = 1; i < cells.length - 1; i++)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Wrap(
                            spacing: 12,
                            runSpacing: 4,
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                headings[i],
                                style: const TextStyle(color: AppColors.muted),
                              ),
                              if (i == 3)
                                PortalStage(f?['portalStatus'])
                              else
                                cells[i],
                            ],
                          ),
                        ),
                      cells.last,
                    ],
                  )
                : Row(
                    children: [
                      for (int i = 0; i < cells.length; i++)
                        Expanded(
                          flex: widths[i],
                          child: Align(
                            alignment: i == cells.length - 1
                                ? Alignment.center
                                : Alignment.centerLeft,
                            child: cells[i],
                          ),
                        ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

// Only open the outstanding issues raised through the parent portal. Staff
// edit the actual profiles and balances through their usual workflows.
Future<void> showFamilyQueries(
  BuildContext context,
  AdmissionsApiClient api,
  String school,
  String id,
) async {
  final path = 'families/$id';
  final load = api.registerRequest(school, path);
  final notes = <String, String>{};
  FamilyRecord? updated;
  bool saving = false;
  String? error;
  await showDialog<void>(
    context: context,
    builder: (dialog) => StatefulBuilder(
      builder: (context, refresh) {
        Future<void> resolve(String child, String category) async {
          if (saving) return;
          final note = notes['$child/$category']?.trim() ?? '';
          if (note.isEmpty) {
            refresh(() => error = 'Enter a resolution first.');
            return;
          }
          refresh(() {
            saving = true;
            error = null;
          });
          try {
            updated = await api.registerRequest(
              school,
              '$path/resolve',
              method: 'POST',
              body: {'childId': child, 'category': category, 'note': note},
            );
          } catch (e) {
            error = e.toString();
          } finally {
            if (context.mounted) refresh(() => saving = false);
          }
        }

        return PopScope<void>(
          canPop: !saving,
          child: AlertDialog(
            scrollable: true,
            title: const Text('Family queries'),
            content: SizedBox(
              width: 470,
              child: FutureBuilder<FamilyRecord>(
                future: load,
                builder: (context, snapshot) {
                  if (snapshot.hasError) return Text(snapshot.error.toString());
                  final family = updated ?? snapshot.data;
                  if (family == null) return const LinearProgressIndicator();
                  final queries = [
                    for (final child in List<FamilyRecord>.from(
                      family['children'],
                    ))
                      for (final (field, category, title) in [
                        ('correction', 'DETAILS', 'Correction'),
                        ('dispute', 'BALANCE', 'Balance query'),
                      ])
                        if (child[field] != null &&
                            child['${field}Resolution'] == null)
                          ExpansionTile(
                            key: ValueKey('${child['id']}/$category'),
                            tilePadding: EdgeInsets.zero,
                            title: Text("${child['name']} · $title"),
                            subtitle: Text(child[field]),
                            children: [
                              Text(
                                category == 'BALANCE'
                                    ? 'Check with the bursar and record any adjustment in Fees first.'
                                    : 'Make any necessary changes in the student profile first.',
                              ),
                              const SizedBox(height: 12),
                              TextFormField(
                                initialValue: notes['${child['id']}/$category'],
                                enabled: !saving,
                                maxLines: 2,
                                maxLength: 500,
                                decoration: const InputDecoration(
                                  labelText: 'Resolution',
                                ),
                                onChanged: (value) =>
                                    notes['${child['id']}/$category'] = value,
                              ),
                              TextButton(
                                onPressed: saving
                                    ? null
                                    : () => resolve(child['id'], category),
                                child: const Text('Record resolution'),
                              ),
                            ],
                          ),
                  ];
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (queries.isEmpty)
                        const Text('No outstanding queries.'),
                      ...queries,
                      if (saving) const LinearProgressIndicator(),
                      if (error != null)
                        Text(
                          error!,
                          style: const TextStyle(color: AppColors.red),
                        ),
                    ],
                  );
                },
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(dialog),
                child: const Text('Close'),
              ),
            ],
          ),
        );
      },
    ),
  );
}

String _invitation(FamilyRecord f) => f['linked'] == true
    ? 'Account linked'
    : switch (f['invitation']) {
        'FAILED' => 'SMS delivery failed',
        'CODE_SENT' => 'Verification pending',
        'VERIFIED' => 'Password setup pending',
        'EXPIRED' => 'Invitation expired',
        'CANCELLED' => 'Invitation cancelled',
        'DISPUTED' => 'Check the guardian’s identity',
        _ => 'Invitation needed',
      };

class ImportedGuardianAccess extends StatefulWidget {
  const ImportedGuardianAccess({
    super.key,
    required this.api,
    required this.school,
    required this.family,
    required this.refresh,
    this.onAssist,
  });
  final AdmissionsApiClient api;
  final String school;
  final FamilyRecord family;
  final VoidCallback refresh;
  final Future<void> Function()? onAssist;

  @override
  State<ImportedGuardianAccess> createState() => _ImportedGuardianAccessState();
}

class _ImportedGuardianAccessState extends State<ImportedGuardianAccess> {
  bool busy = false;
  void refresh() {
    if (mounted) widget.refresh();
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
    FamilyRecord? letter;
    await run(() async {
      letter = await request(family, '/invite', method: 'POST');
    });
    if (!mounted || letter == null) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => _Letter(letter: letter!),
    );
    refresh();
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

  Future<void> viewQueries(FamilyRecord family) async {
    await showFamilyQueries(context, widget.api, widget.school, family['id']);
    if (mounted) refresh();
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.family;
    final linked = f['linked'] == true;
    final status = f['invitation'];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Parent portal access',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text('+${f['phone']} · ${_invitation(f)}'),
            Text(
              f['confirmed'] == true
                  ? 'Family confirmed'
                  : 'Awaiting family confirmation',
            ),
            if (f['disputes'] != 0 || f['corrections'] != 0)
              Text(
                '${f['disputes']} balance queries · ${f['corrections']} corrections to review',
              ),
            if (busy) const LinearProgressIndicator(),
            if (!SchoolAdminImpersonationScope.active(context)) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  if (widget.onAssist != null)
                    OutlinedButton.icon(
                      icon: const Icon(
                        Icons.manage_accounts_outlined,
                        size: 18,
                      ),
                      onPressed: busy ? null : () => run(widget.onAssist!),
                      label: const Text('Impersonate parent'),
                    ),
                  if (hasFamilyQueries(f))
                    OutlinedButton(
                      onPressed: busy ? null : () => viewQueries(f),
                      child: const Text('View family queries'),
                    ),
                  if (!linked) ...[
                    FilledButton(
                      onPressed: busy ? null : () => send(f),
                      child: Text(
                        status == 'PENDING'
                            ? 'Invite parent'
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
