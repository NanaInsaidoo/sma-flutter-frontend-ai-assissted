import 'package:file_picker/file_picker.dart' as picker;
import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../data/finance_api_client.dart';
import 'finance_form_dialog.dart';

class BankReconciliationScreen extends StatefulWidget {
  const BankReconciliationScreen({
    super.key,
    required this.schoolId,
    required this.api,
    this.pickStatement,
  });

  final String schoolId;
  final FinanceApiClient api;
  final Future<picker.PlatformFile?> Function()? pickStatement;

  @override
  State<BankReconciliationScreen> createState() =>
      _BankReconciliationScreenState();
}

class _Statement {
  final search = TextEditingController();
  picker.PlatformFile? file;
}

class _BankReconciliationScreenState extends State<BankReconciliationScreen> {
  final _statements = [_Statement()];
  final _accounts = <String>[];
  bool _loading = true;
  bool _failed = false;
  bool _picking = false;
  DateTime? _completedOn;

  bool get _canComplete =>
      !_picking && _statements.every((row) => row.file != null);

  @override
  void initState() {
    super.initState();
    _loadAccounts();
  }

  @override
  void dispose() {
    for (final row in _statements) {
      row.search.dispose();
    }
    super.dispose();
  }

  Future<void> _loadAccounts() async {
    try {
      final register =
          await widget.api.get(
                '/api/schools/${widget.schoolId}/finance/register',
              )
              as Map;
      final accounts = (register['accounts'] as List).whereType<Map>().where(
        (row) =>
            row['status'] == 'APPROVED' &&
            (row['kind'] == 'BANK' || row['kind'] == 'MOMO'),
      );
      if (!mounted) return;
      setState(() {
        for (final row in accounts) {
          final name = (row['accountName'] as String?)?.trim() ?? '';
          _accounts.add(
            name.isEmpty ? row['label'] as String : "$name · ${row['label']}",
          );
        }
        _loading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _failed = true;
        });
      }
    }
  }

  Future<void> _addAccount(_Statement row) async {
    row.search.clear();
    final label = await showDialog<String>(
      context: context,
      builder: (_) => const _AccountDialog(),
    );
    if (!mounted || label == null) return;
    // Different accounts can share the same last four digits.
    final matches = _accounts
        .where((account) => account == label || account.startsWith('$label · '))
        .length;
    final display = matches == 0 ? label : '$label · ${matches + 1}';
    setState(() {
      _accounts.add(display);
      row.search.text = display;
    });
  }

  void _remove(_Statement row) {
    setState(() {
      if (_statements.length == 1) {
        row.search.clear();
        row.file = null;
      } else {
        _statements.remove(row);
        row.search.dispose();
      }
    });
  }

  Future<void> _attach(_Statement row) async {
    setState(() => _picking = true);
    try {
      final file = widget.pickStatement != null
          ? await widget.pickStatement!()
          : (await picker.FilePicker.pickFiles(withData: true))?.files.single;
      if (!mounted || file == null) return;
      if (file.bytes == null || file.bytes!.isEmpty) {
        throw const FormatException();
      }
      setState(() {
        row.file = file;
      });
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not read the statement. Choose another file.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Widget _accountPicker(_Statement row) => DropdownMenu<String>(
    controller: row.search,
    expandedInsets: EdgeInsets.zero,
    menuHeight: 320,
    enabled: !_picking,
    enableFilter: true,
    requestFocusOnTap: true,
    label: const Text('Search school accounts'),
    hintText: 'Account name, bank or last four digits',
    leadingIcon: const Icon(Icons.search),
    filterCallback: (entries, filter) {
      final query = filter.trim().toLowerCase();
      return entries
          .where(
            (entry) =>
                entry.value.isEmpty ||
                entry.label.toLowerCase().contains(query),
          )
          .toList();
    },
    dropdownMenuEntries: [
      for (final account in _accounts)
        if (!_statements.any(
          (other) => other != row && other.search.text == account,
        ))
          DropdownMenuEntry(value: account, label: account),
      const DropdownMenuEntry(
        value: '',
        label: 'Add new account',
        leadingIcon: Icon(Icons.add),
      ),
    ],
    onSelected: (value) {
      if (value == '') {
        _addAccount(row);
      } else {
        setState(() {});
      }
    },
  );

  Widget _statementRow(_Statement row) {
    final file = row.file;
    final details = file == null
        ? _accountPicker(row)
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                row.search.text,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  const Icon(
                    Icons.description_outlined,
                    color: AppColors.green,
                    size: 19,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      file.name,
                      style: const TextStyle(color: AppColors.text),
                    ),
                  ),
                ],
              ),
            ],
          );
    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: ValueListenableBuilder<TextEditingValue>(
            valueListenable: row.search,
            builder: (context, search, _) {
              final valid =
                  _accounts.contains(search.text) &&
                  !_statements.any(
                    (other) => other != row && other.search.text == search.text,
                  );
              return FilledButton.icon(
                onPressed: _picking || !valid ? null : () => _attach(row),
                icon: const Icon(Icons.upload_file_outlined),
                label: Text(
                  file == null
                      ? 'Upload reconciliation statement'
                      : 'Replace reconciliation statement',
                ),
              );
            },
          ),
        ),
        if (_statements.length > 1 || file != null)
          IconButton(
            tooltip: 'Remove statement',
            onPressed: _picking ? null : () => _remove(row),
            icon: const Icon(Icons.close),
          ),
      ],
    );
    return LayoutBuilder(
      key: ObjectKey(row),
      builder: (context, constraints) {
        if (_completedOn != null) return details;
        if (constraints.maxWidth < 740) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [details, const SizedBox(height: 12), actions],
          );
        }
        return Row(
          children: [
            Expanded(child: details),
            const SizedBox(width: 20),
            SizedBox(width: 350, child: actions),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final completedOn = _completedOn;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 48),
      children: [
        Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Bank reconciliation',
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                    color: AppColors.text,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Leaving or refreshing clears your statements, notes and completion status.',
                  style: TextStyle(color: AppColors.muted),
                ),
                const SizedBox(height: 20),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'Reconciliation statements',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 18),
                        if (_loading)
                          const LinearProgressIndicator()
                        else ...[
                          if (_failed)
                            const Text(
                              'School accounts could not be loaded. You can add an account here.',
                            ),
                          for (final row in _statements) ...[
                            _statementRow(row),
                            if (row != _statements.last || completedOn == null)
                              const Divider(height: 32),
                          ],
                          if (completedOn == null)
                            Align(
                              alignment: Alignment.centerLeft,
                              child: OutlinedButton.icon(
                                onPressed: _picking
                                    ? null
                                    : () => setState(() {
                                        _statements.add(_Statement());
                                      }),
                                icon: const Icon(Icons.add),
                                label: const Text('Add statement'),
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: TextField(
                      readOnly: completedOn != null,
                      minLines: 3,
                      maxLines: 7,
                      decoration: const InputDecoration(
                        labelText: 'Concerns or irregularities (optional)',
                        hintText: 'Describe anything that needs attention.',
                        alignLabelWithHint: true,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                if (completedOn != null)
                  Card(
                    color: AppColors.greenSoft,
                    child: ListTile(
                      leading: const Icon(
                        Icons.check_circle,
                        color: AppColors.green,
                      ),
                      title: Text(
                        'Bank reconciliation completed on ${MaterialLocalizations.of(context).formatMediumDate(completedOn)}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  )
                else if (!_loading)
                  Wrap(
                    alignment: WrapAlignment.end,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 16,
                    runSpacing: 12,
                    children: [
                      if (!_canComplete)
                        const Text(
                          'Upload a statement for each row to complete today’s reconciliation.',
                        ),
                      FilledButton.icon(
                        onPressed: _canComplete
                            ? () =>
                                  setState(() => _completedOn = DateTime.now())
                            : null,
                        icon: const Icon(Icons.check_circle_outline),
                        label: const Text(
                          'Complete bank reconciliation for today',
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

// Bank of Ghana's Banks register. Rural and community banks can be entered separately.
// https://www.bog.gov.gh/supervision-regulation/registered-institutions/banks/
const _ghanaBanks = [
  'Absa Bank Ghana Ltd',
  'Access Bank (Ghana) Plc',
  'Agricultural Development Bank Plc',
  'Bank of Africa Ghana Limited',
  'CalBank Plc',
  'Consolidated Bank Ghana Limited',
  'Ecobank Ghana Plc',
  'Fidelity Bank (Ghana) Ltd',
  'First Atlantic Bank Plc',
  'First Bank (Ghana) Ltd',
  'First National Bank (Ghana) Limited',
  'GCB Bank Plc',
  'Guaranty Trust Bank (Ghana) Ltd',
  'National Investment Bank Plc',
  'OmniBSIC Bank Ghana Ltd',
  'Prudential Bank Limited',
  'Republic Bank (Ghana) Plc',
  'Societe General Ghana Plc',
  'Stanbic Bank Ghana Limited',
  'Standard Chartered Bank Ghana Plc',
  'United Bank for Africa (Ghana) Limited',
  'Universal Merchant Bank Ghana Ltd',
  'Zenith Bank (Ghana) Limited',
];
const _otherBank = 'Other bank';

class _AccountDialog extends StatefulWidget {
  const _AccountDialog();

  @override
  State<_AccountDialog> createState() => _AccountDialogState();
}

class _AccountDialogState extends State<_AccountDialog> {
  final _form = GlobalKey<FormState>();
  String _name = '';
  final _bankSearch = TextEditingController();
  String _otherBankName = '';
  String _number = '';

  @override
  void dispose() {
    _bankSearch.dispose();
    super.dispose();
  }

  void _save() {
    if (!_form.currentState!.validate()) return;
    _form.currentState!.save();
    final bank = _bankSearch.text == _otherBank
        ? _otherBankName
        : _bankSearch.text;
    Navigator.pop(
      context,
      '$_name · $bank · •••• ${_number.substring(_number.length - 4)}',
    );
  }

  @override
  Widget build(BuildContext context) => FinanceFormDialog(
    title: 'Add new account',
    subtitle: 'This account is available until you leave or refresh the page.',
    primaryLabel: 'Save',
    onPrimary: _save,
    child: Form(
      key: _form,
      autovalidateMode: AutovalidateMode.onUserInteraction,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            autofocus: true,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(labelText: 'Account name'),
            validator: (value) =>
                value!.trim().isEmpty ? 'Enter the account name.' : null,
            onSaved: (value) => _name = value!.trim(),
          ),
          const SizedBox(height: 16),
          TextFormField(
            textInputAction: TextInputAction.next,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(labelText: 'Account number'),
            validator: (value) {
              final number = value!.replaceAll(RegExp(r'[\s-]'), '');
              return RegExp(r'^[a-zA-Z0-9]{4,34}$').hasMatch(number)
                  ? null
                  : 'Enter 4 to 34 letters or digits.';
            },
            onSaved: (value) =>
                _number = value!.replaceAll(RegExp(r'[\s-]'), ''),
          ),
          const SizedBox(height: 16),
          FormField<String>(
            validator: (_) =>
                _ghanaBanks.contains(_bankSearch.text) ||
                    _bankSearch.text == _otherBank
                ? null
                : 'Select a bank or choose Other bank.',
            builder: (field) => DropdownMenu<String>(
              controller: _bankSearch,
              expandedInsets: EdgeInsets.zero,
              menuHeight: 280,
              label: const Text('Bank'),
              hintText: 'Search banks in Ghana',
              enableFilter: true,
              requestFocusOnTap: true,
              errorText: field.errorText,
              filterCallback: (entries, filter) {
                final query = filter.trim().toLowerCase();
                return entries
                    .where(
                      (entry) =>
                          entry.value == _otherBank ||
                          entry.label.toLowerCase().contains(query),
                    )
                    .toList();
              },
              dropdownMenuEntries: [
                for (final bank in _ghanaBanks)
                  DropdownMenuEntry(value: bank, label: bank),
                const DropdownMenuEntry(value: _otherBank, label: _otherBank),
              ],
              onSelected: field.didChange,
            ),
          ),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: _bankSearch,
            builder: (context, search, _) {
              if (search.text != _otherBank) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(top: 16),
                child: TextFormField(
                  textInputAction: TextInputAction.done,
                  decoration: const InputDecoration(labelText: 'Bank name'),
                  validator: (value) =>
                      value!.trim().isEmpty ? 'Enter the bank name.' : null,
                  onSaved: (value) => _otherBankName = value!.trim(),
                  onFieldSubmitted: (_) => _save(),
                ),
              );
            },
          ),
        ],
      ),
    ),
  );
}
