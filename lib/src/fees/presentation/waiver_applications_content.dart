import 'package:flutter/material.dart';

import '../../common/approver_picker.dart';
import '../../leave/presentation/leave_date_format.dart';
import '../../theme/app_theme.dart';
import '../data/fee_api_client.dart';
import '../domain/fee_models.dart';
import '../domain/waiver_application_models.dart';
import 'fee_activity_table.dart';
import 'waiver_financial_report_dialog.dart';
import 'waiver_skipped_students_report.dart';

String _money(double value) => 'GH₵ ${value.toStringAsFixed(2)}';
String _percentage(double value) =>
    '${value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '')}%';
String _signedAdjustment(double amount, bool isSurcharge) => amount == 0
    ? _money(amount)
    : '${isSurcharge ? '+' : '−'}${_money(amount)}';
String _date(DateTime? date) =>
    date == null ? '—' : '${date.day}/${date.month}/${date.year}';

Future<bool> showWaiverTemplateDialog(
  BuildContext context, {
  required FeeApiClient api,
  required String schoolId,
  FeeWaiverType? existing,
}) async =>
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _WaiverTemplateDialog(
        api: api,
        schoolId: schoolId,
        existing: existing,
      ),
    ) ??
    false;

class _WaiverTemplateDialog extends StatefulWidget {
  const _WaiverTemplateDialog({
    required this.api,
    required this.schoolId,
    this.existing,
  });
  final FeeApiClient api;
  final String schoolId;
  final FeeWaiverType? existing;
  @override
  State<_WaiverTemplateDialog> createState() => _WaiverTemplateDialogState();
}

class _WaiverTemplateDialogState extends State<_WaiverTemplateDialog> {
  late final _name = TextEditingController(text: widget.existing?.name ?? '');
  late final _description = TextEditingController(
    text: widget.existing?.description ?? '',
  );
  late final _value = TextEditingController(
    text: widget.existing?.defaultValue.toString() ?? '',
  );
  late String _valueType = widget.existing?.valueType ?? 'PERCENTAGE';
  late String _adjustmentType = widget.existing?.adjustmentType ?? 'DISCOUNT';
  late String _scope = widget.existing?.scope ?? 'ALL_FEES';
  late final Set<int> _fees = {...?widget.existing?.feeMasterItemIds};
  List<FeeMasterItem> _catalogue = [];
  bool _loading = true, _saving = false;
  String? _error, _catalogueError;

  @override
  void initState() {
    super.initState();
    _loadCatalogue();
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _value.dispose();
    super.dispose();
  }

  Future<void> _loadCatalogue() async {
    try {
      final fees = await widget.api.getFeeMasterItems(widget.schoolId);
      if (mounted) {
        setState(() {
          _catalogue = fees
              .where((fee) => fee.hasApprovedVersion && fee.active)
              .toList();
          _loading = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _catalogueError = '$error';
          _loading = false;
        });
      }
    }
  }

  Future<void> _save() async {
    final amount = double.tryParse(_value.text.trim());
    if (_name.text.trim().isEmpty ||
        amount == null ||
        !amount.isFinite ||
        amount <= 0 ||
        (_adjustmentType == 'DISCOUNT' &&
            _valueType == 'PERCENTAGE' &&
            amount > 100)) {
      setState(() => _error = 'Enter a name and a valid adjustment value.');
      return;
    }
    if (_scope == 'SELECTED_FEE_ITEMS' && _fees.isEmpty) {
      setState(() => _error = 'Select at least one fee item.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.api.saveWaiverType(
        customSchoolId: widget.schoolId,
        waiverTypeId: widget.existing?.id,
        name: _name.text,
        description: _description.text,
        valueType: _valueType,
        adjustmentType: _adjustmentType,
        defaultValue: amount,
        scope: _scope,
        feeMasterItemIds: _scope == 'SELECTED_FEE_ITEMS' ? _fees.toList() : [],
      );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = '$error';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => _ApplicationDialog(
    title: widget.existing == null
        ? 'Create adjustment template'
        : 'Edit adjustment template',
    body: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<String>(
          key: const Key('template-adjustment-type'),
          value: _adjustmentType,
          decoration: const InputDecoration(labelText: 'Adjustment type *'),
          items: const [
            DropdownMenuItem(value: 'DISCOUNT', child: Text('Discount')),
            DropdownMenuItem(value: 'SURCHARGE', child: Text('Surcharge')),
          ],
          onChanged: _saving
              ? null
              : (value) => setState(() => _adjustmentType = value!),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _name,
          enabled: !_saving,
          decoration: const InputDecoration(labelText: 'Template name *'),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _description,
          enabled: !_saving,
          maxLines: 2,
          decoration: const InputDecoration(labelText: 'Description'),
        ),
        const SizedBox(height: 14),
        DropdownButtonFormField<String>(
          value: _valueType,
          decoration: const InputDecoration(labelText: 'Calculation method *'),
          items: const [
            DropdownMenuItem(value: 'PERCENTAGE', child: Text('Percentage')),
            DropdownMenuItem(
              value: 'FIXED_AMOUNT',
              child: Text('Fixed amount per student'),
            ),
          ],
          onChanged: _saving
              ? null
              : (value) => setState(() => _valueType = value!),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _value,
          enabled: !_saving,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: _valueType == 'PERCENTAGE'
                ? 'Percentage *'
                : 'Amount per student (GH₵) *',
            helperText: _valueType == 'PERCENTAGE'
                ? (_adjustmentType == 'SURCHARGE'
                      ? 'Based on the original assessed fee amounts.'
                      : 'After approved fee adjustments, before payments.')
                : null,
          ),
        ),
        const SizedBox(height: 14),
        DropdownButtonFormField<String>(
          value: _scope,
          decoration: const InputDecoration(labelText: 'Applies to *'),
          items: const [
            DropdownMenuItem(
              value: 'ALL_FEES',
              child: Text('All assessed fees'),
            ),
            DropdownMenuItem(
              value: 'SELECTED_FEE_ITEMS',
              child: Text('Specific fee items'),
            ),
          ],
          onChanged: _saving
              ? null
              : (value) => setState(() => _scope = value!),
        ),
        if (_scope == 'SELECTED_FEE_ITEMS') ...[
          const SizedBox(height: 14),
          if (_loading)
            const Center(child: CircularProgressIndicator())
          else if (_catalogueError != null)
            Text('Could not load fee items. $_catalogueError')
          else
            _SelectionList(
              title: 'Fee items',
              options: _catalogue.map((fee) => (fee.id, fee.itemName)).toList(),
              selected: _fees,
              enabled: !_saving,
              onChanged: (id, selected) => setState(() {
                if (selected) {
                  _fees.add(id);
                } else {
                  _fees.remove(id);
                }
              }),
            ),
        ],
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
      ],
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.pop(context, false),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _saving || (_scope == 'SELECTED_FEE_ITEMS' && _loading)
            ? null
            : _save,
        child: Text(_saving ? 'Saving…' : 'Save template'),
      ),
    ],
  );
}

Future<bool> showWaiverApplicationForm(
  BuildContext context, {
  required FeeApiClient api,
  required String schoolId,
  required int termId,
  required List<FeeWaiverType> templates,
  required int? userId,
  WaiverApplication? previous,
  bool revoke = false,
}) async =>
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ApplicationForm(
        api: api,
        schoolId: schoolId,
        termId: termId,
        templates: templates,
        userId: userId,
        previous: previous,
        revoke: revoke,
      ),
    ) ??
    false;

class _ApplicationForm extends StatefulWidget {
  const _ApplicationForm({
    required this.api,
    required this.schoolId,
    required this.termId,
    required this.templates,
    required this.userId,
    this.previous,
    required this.revoke,
  });
  final FeeApiClient api;
  final String schoolId;
  final int termId;
  final List<FeeWaiverType> templates;
  final int? userId;
  final WaiverApplication? previous;
  final bool revoke;

  @override
  State<_ApplicationForm> createState() => _ApplicationFormState();
}

class _ApplicationFormState extends State<_ApplicationForm> {
  final _reason = TextEditingController();
  final _scroll = ScrollController();
  WaiverApplicationOptions? _options;
  List<FeeMasterItem> _catalogue = [];
  List<FeeAdjustmentApprover> _approvers = [];
  WaiverApplicationDraft? _draft;
  WaiverApplicationPreview? _preview;
  int? _templateId, _approverId;
  double? _value;
  String _targetScope = 'SCHOOL_WIDE',
      _feeScope = 'ALL_FEES',
      _valueType = 'PERCENTAGE',
      _adjustmentType = 'DISCOUNT';
  String? _gradeKey;
  final _sections = <int>{};
  final _fees = <int>{};
  bool _loading = true, _busy = false;
  String? _error, _scopeNotice;

  bool get _isSchoolWide => _targetScope == 'SCHOOL_WIDE';
  bool get _choosingSections => _targetScope == 'SELECTED_SECTIONS';
  List<WaiverSectionOption> get _gradeSections =>
      _options?.sections
          .where((section) => section.gradeKey == _gradeKey)
          .toList() ??
      const [];

  @override
  void initState() {
    super.initState();
    final previous = widget.previous?.preview.draft;
    if (previous != null) {
      _templateId = previous.templateId;
      _targetScope = previous.targetScope;
      _gradeKey = previous.gradeKey;
      _sections.addAll(previous.sectionIds);
      _feeScope = previous.feeScope;
      _fees.addAll(previous.feeMasterItemIds);
      _valueType = previous.valueType;
      _adjustmentType = widget.previous!.preview.isSurcharge
          ? 'SURCHARGE'
          : 'DISCOUNT';
      _value = previous.value;
      // A revision takes the active template's current terms. Revocations use
      // the historical application, including when its template is retired.
      if (!widget.revoke) {
        for (final template in widget.templates) {
          if (template.id == previous.templateId && template.active) {
            _valueType = template.valueType;
            _value = template.defaultValue;
            break;
          }
        }
      }
    }
    _load();
  }

  @override
  void dispose() {
    _reason.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final results = await Future.wait<Object>([
        widget.revoke
            ? Future.value(const WaiverApplicationOptions([], []))
            : widget.api.getWaiverApplicationOptions(widget.schoolId),
        widget.revoke
            ? Future<List<FeeMasterItem>>.value(const [])
            : widget.api.getFeeMasterItems(widget.schoolId),
        widget.api.getFeeAdjustmentApprovers(widget.schoolId),
      ]);
      if (!mounted) return;
      setState(() {
        _options = results[0] as WaiverApplicationOptions;
        _catalogue = (results[1] as List<FeeMasterItem>)
            .where(
              (fee) =>
                  fee.hasApprovedVersion &&
                  (fee.active || _fees.contains(fee.id)),
            )
            .toList();
        _approvers = (results[2] as List<FeeAdjustmentApprover>)
            .where((a) => a.id != widget.userId)
            .toList();
        _restoreTarget();
        _loading = false;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = '$error';
          _loading = false;
        });
      }
    }
  }

  void _restoreTarget() {
    if (widget.revoke || _isSchoolWide) return;
    final options = _options!;
    // Older section applications have no grade on their saved definition.
    // Restore a grade only when the existing section selection identifies one.
    if (_choosingSections && _gradeKey == null) {
      final gradeKeys = options.sections
          .where((section) => _sections.contains(section.id))
          .map((section) => section.gradeKey)
          .toSet();
      if (gradeKeys.length == 1) _gradeKey = gradeKeys.single;
      if (gradeKeys.length > 1) {
        _scopeNotice =
            'This application covers multiple grades. Select one grade and its sections to revise the coverage.';
      }
    }
    if (!options.grades.any((grade) => grade.key == _gradeKey)) {
      _gradeKey = null;
      _sections.clear();
      _scopeNotice ??=
          'Select a grade to review the coverage of this application.';
      return;
    }
    if (_choosingSections) {
      final count = _sections.length;
      _sections.retainAll(_gradeSections.map((section) => section.id).toSet());
      if (_sections.length != count) {
        _scopeNotice =
            'Some previous sections are no longer available in this grade. Review the section selection.';
      }
    }
  }

  void _selectTemplate(int? id) {
    if (id == null) return;
    final template = widget.templates.firstWhere((t) => t.id == id);
    setState(() {
      _templateId = id;
      _valueType = template.valueType;
      _adjustmentType = template.adjustmentType;
      _feeScope = template.scope;
      _value = template.defaultValue;
      _fees
        ..clear()
        ..addAll(template.feeMasterItemIds);
    });
  }

  Future<void> _review() async {
    final amount = _value;
    if (_templateId == null ||
        amount == null ||
        !amount.isFinite ||
        amount <= 0 ||
        (_adjustmentType == 'DISCOUNT' &&
            _valueType == 'PERCENTAGE' &&
            amount > 100) ||
        _reason.text.trim().isEmpty) {
      setState(
        () =>
            _error = 'Select a valid adjustment template and provide a reason.',
      );
      return;
    }
    if (!widget.revoke &&
        ((!_isSchoolWide && _gradeKey == null) ||
            (_choosingSections && _sections.isEmpty) ||
            (_feeScope == 'SELECTED_FEE_ITEMS' && _fees.isEmpty))) {
      setState(
        () => _error =
            'Choose the grade, sections or fee items for this application.',
      );
      return;
    }
    final draft = WaiverApplicationDraft(
      academicTermId: widget.termId,
      templateId: _templateId!,
      targetScope: _targetScope,
      gradeKey: _isSchoolWide ? null : _gradeKey,
      sectionIds: _choosingSections ? _sections.toList() : [],
      feeScope: _feeScope,
      feeMasterItemIds: _feeScope == 'SELECTED_FEE_ITEMS' ? _fees.toList() : [],
      valueType: _valueType,
      value: amount,
      reason: _reason.text.trim(),
      previousApplicationId: widget.previous?.id,
      revoke: widget.revoke,
    );
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final preview = await widget.api.previewWaiverApplication(
        widget.schoolId,
        draft,
      );
      if (!mounted) return;
      setState(() {
        _draft = draft;
        _preview = preview;
      });
      if (_scroll.hasClients) _scroll.jumpTo(0);
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submit() async {
    if (_draft == null || _preview == null || _approverId == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.api.submitWaiverApplication(
        widget.schoolId,
        _draft!,
        _preview!.previewToken,
        _approverId!,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = '$error';
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final previous = widget.previous;
    final preview = _preview;
    final adjustment = _adjustmentType == 'SURCHARGE'
        ? 'surcharge'
        : 'discount';
    final value = _value;
    final schoolOrGrade = _isSchoolWide ? 'SCHOOL_WIDE' : 'GRADE_WIDE';
    final title = widget.revoke
        ? 'Revoke $adjustment'
        : previous != null
        ? 'Revise $adjustment'
        : _templateId == null
        ? 'Apply a group adjustment'
        : 'Apply a $adjustment template';
    return _ApplicationDialog(
      title: preview == null
          ? title
          : 'Review ${widget.revoke ? 'revocation' : '${preview.adjustmentNoun} application'}',
      scroll: _scroll,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_options != null) ...[
                  if (preview == null) ...[
                    if (previous == null)
                      DropdownButtonFormField<int>(
                        value: _templateId,
                        decoration: const InputDecoration(
                          labelText: 'Template *',
                        ),
                        isExpanded: true,
                        items: widget.templates
                            .where((t) => t.active)
                            .map(
                              (t) => DropdownMenuItem(
                                value: t.id,
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        t.name,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      t.adjustmentLabel,
                                      style: Theme.of(
                                        context,
                                      ).textTheme.bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: _busy ? null : _selectTemplate,
                      )
                    else
                      Text(
                        previous.preview.templateName,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    if (widget.revoke) ...[
                      const SizedBox(height: 12),
                      Text(
                        '${previous!.preview.targetLabel} · ${previous.preview.coverage}',
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Current $adjustment ${_money(previous.preview.proposedDiscount)}',
                      ),
                    ] else ...[
                      if (value != null) ...[
                        const SizedBox(height: 16),
                        InputDecorator(
                          decoration: const InputDecoration(
                            labelText: 'Template adjustment',
                            suffixIcon: Icon(Icons.lock_outline, size: 18),
                          ),
                          child: Text(
                            _valueType == 'PERCENTAGE'
                                ? '${value.toStringAsFixed(2)}% $adjustment'
                                : '${_money(value)} $adjustment per student',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        if (_valueType == 'PERCENTAGE') ...[
                          const SizedBox(height: 6),
                          Text(
                            _adjustmentType == 'SURCHARGE'
                                ? 'Based on the original assessed fee amounts.'
                                : 'After approved fee adjustments, before payments.',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ],
                      const SizedBox(height: 20),
                      DropdownButtonFormField<String>(
                        key: const Key('group-target-scope'),
                        value: schoolOrGrade,
                        decoration: const InputDecoration(
                          labelText: 'Apply to students in *',
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'SCHOOL_WIDE',
                            child: Text('Select whole school'),
                          ),
                          DropdownMenuItem(
                            value: 'GRADE_WIDE',
                            child: Text('Select grade'),
                          ),
                        ],
                        onChanged: _busy
                            ? null
                            : (value) {
                                if (value == null || value == schoolOrGrade) {
                                  return;
                                }
                                setState(() {
                                  _targetScope = value;
                                  _gradeKey = null;
                                  _sections.clear();
                                  _scopeNotice = null;
                                });
                              },
                      ),
                      if (_scopeNotice != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          _scopeNotice!,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                      if (!_isSchoolWide) ...[
                        const SizedBox(height: 12),
                        DropdownButtonFormField<String>(
                          key: const Key('group-grade'),
                          value: _options!.grades.any((g) => g.key == _gradeKey)
                              ? _gradeKey
                              : null,
                          decoration: const InputDecoration(
                            labelText: 'Grade *',
                          ),
                          isExpanded: true,
                          items: _options!.grades
                              .map(
                                (g) => DropdownMenuItem(
                                  value: g.key,
                                  child: Text(g.name),
                                ),
                              )
                              .toList(),
                          onChanged: _busy
                              ? null
                              : (value) => setState(() {
                                  if (_gradeKey != value) _sections.clear();
                                  _gradeKey = value;
                                  _scopeNotice = null;
                                }),
                        ),
                      ],
                      if (!_isSchoolWide && _gradeKey != null) ...[
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            ChoiceChip(
                              label: const Text('Select all sections'),
                              selected: !_choosingSections,
                              onSelected: _busy
                                  ? null
                                  : (selected) {
                                      if (selected) {
                                        setState(() {
                                          _targetScope = 'GRADE_WIDE';
                                          _sections.clear();
                                        });
                                      }
                                    },
                            ),
                            ChoiceChip(
                              label: const Text('Pick and choose sections'),
                              selected: _choosingSections,
                              onSelected: _busy
                                  ? null
                                  : (selected) {
                                      if (selected) {
                                        setState(
                                          () => _targetScope =
                                              'SELECTED_SECTIONS',
                                        );
                                      }
                                    },
                            ),
                          ],
                        ),
                      ],
                      if (_choosingSections && _gradeKey != null) ...[
                        const SizedBox(height: 12),
                        _SelectionList(
                          key: ValueKey(_gradeKey),
                          title: 'Sections',
                          options: _gradeSections
                              .map((s) => (s.id, s.name))
                              .toList(),
                          selected: _sections,
                          enabled: !_busy,
                          onChanged: (id, selected) => setState(
                            () => selected
                                ? _sections.add(id)
                                : _sections.remove(id),
                          ),
                        ),
                      ],
                      const SizedBox(height: 20),
                      DropdownButtonFormField<String>(
                        value: _feeScope,
                        decoration: const InputDecoration(
                          labelText: 'Fee coverage *',
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'ALL_FEES',
                            child: Text('All assessed fees'),
                          ),
                          DropdownMenuItem(
                            value: 'SELECTED_FEE_ITEMS',
                            child: Text('Specific fee items'),
                          ),
                        ],
                        onChanged: _busy
                            ? null
                            : (value) => setState(() => _feeScope = value!),
                      ),
                      if (_feeScope == 'SELECTED_FEE_ITEMS') ...[
                        const SizedBox(height: 12),
                        _SelectionList(
                          title: 'Fee items',
                          options: _catalogue
                              .map((f) => (f.id, f.itemName))
                              .toList(),
                          selected: _fees,
                          enabled: !_busy,
                          onChanged: (id, selected) => setState(
                            () => selected ? _fees.add(id) : _fees.remove(id),
                          ),
                        ),
                      ],
                    ],
                    const SizedBox(height: 16),
                    TextField(
                      controller: _reason,
                      enabled: !_busy,
                      decoration: const InputDecoration(labelText: 'Reason *'),
                      maxLines: 3,
                      maxLength: 1000,
                    ),
                  ] else ...[
                    _ImpactPreview(
                      preview: preview,
                      showPrevious: previous != null,
                    ),
                    const SizedBox(height: 20),
                    Text(
                      'Approving administrator',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    if (_approvers.isEmpty)
                      const Text('No other eligible approvers are available.'),
                    ApproverPicker<int>(
                      options: _approvers
                          .map(
                            (a) => ApproverOption(
                              value: a.id,
                              name: a.name,
                              role: a.role,
                            ),
                          )
                          .toList(),
                      selected: {if (_approverId != null) _approverId!},
                      onChanged: _busy
                          ? null
                          : (id, _) => setState(() => _approverId = id),
                    ),
                  ],
                ],
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
              ],
            ),
      actions: [
        TextButton(
          onPressed: _busy
              ? null
              : () {
                  if (preview != null) {
                    setState(() {
                      _preview = null;
                      _draft = null;
                      _error = null;
                    });
                    if (_scroll.hasClients) _scroll.jumpTo(0);
                  } else {
                    Navigator.pop(context, false);
                  }
                },
          child: Text(preview == null ? 'Cancel' : 'Back'),
        ),
        FilledButton.icon(
          onPressed: _loading || _busy || _options == null
              ? null
              : preview == null
              ? _review
              : (_approverId == null ||
                    (preview.eligibleStudents == 0 && previous == null))
              ? null
              : _submit,
          icon: _busy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Icon(
                  preview == null
                      ? Icons.fact_check_outlined
                      : Icons.send_outlined,
                ),
          label: Text(preview == null ? 'Preview impact' : 'Send for approval'),
        ),
      ],
    );
  }
}

class _SelectionList extends StatefulWidget {
  const _SelectionList({
    super.key,
    required this.title,
    required this.options,
    required this.selected,
    required this.enabled,
    required this.onChanged,
  });
  final String title;
  final List<(int, String)> options;
  final Set<int> selected;
  final bool enabled;
  final void Function(int, bool) onChanged;

  @override
  State<_SelectionList> createState() => _SelectionListState();
}

class _SelectionListState extends State<_SelectionList> {
  String _query = '';
  @override
  Widget build(BuildContext context) {
    final matching = widget.options.where(
      (option) => option.$2.toLowerCase().contains(_query),
    );
    final chips = Wrap(
      spacing: 8,
      runSpacing: 6,
      children: matching
          .map(
            (option) => FilterChip(
              label: Text(option.$2),
              selected: widget.selected.contains(option.$1),
              onSelected: widget.enabled
                  ? (checked) => widget.onChanged(option.$1, checked)
                  : null,
            ),
          )
          .toList(),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${widget.title} (${widget.selected.length} selected)',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 8),
        if (widget.options.length > 10) ...[
          TextField(
            decoration: InputDecoration(
              hintText: 'Search ${widget.title.toLowerCase()}',
              prefixIcon: const Icon(Icons.search),
            ),
            onChanged: (value) =>
                setState(() => _query = value.trim().toLowerCase()),
          ),
          const SizedBox(height: 8),
        ],
        if (matching.isEmpty)
          Text('No ${widget.title.toLowerCase()} match.')
        else if (widget.options.length > 10)
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 240),
            child: SingleChildScrollView(child: chips),
          )
        else
          chips,
      ],
    );
  }
}

class _ApplicationDialog extends StatelessWidget {
  const _ApplicationDialog({
    required this.title,
    required this.body,
    required this.actions,
    this.scroll,
    this.scrollableBody = false,
    this.footer,
    this.error,
  });
  final String title;
  final Widget body;
  final List<Widget> actions;
  final ScrollController? scroll;
  final bool scrollableBody;
  final Widget? footer;
  final String? error;

  @override
  Widget build(BuildContext context) => Dialog(
    insetPadding: const EdgeInsets.all(20),
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: 740,
        maxHeight:
            MediaQuery.sizeOf(context).height * (scrollableBody ? .92 : .88),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 22, 24, 18),
            child: Text(
              title,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
          ),
          const Divider(height: 1),
          Flexible(
            child: scrollableBody
                ? body
                : SingleChildScrollView(
                    controller: scroll,
                    padding: const EdgeInsets.all(24),
                    child: body,
                  ),
          ),
          const Divider(height: 1),
          if (footer != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
              child: footer!,
            ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
              child: Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
            child: OverflowBar(
              alignment: MainAxisAlignment.end,
              spacing: 8,
              overflowSpacing: 8,
              children: actions,
            ),
          ),
        ],
      ),
    ),
  );
}

class _ImpactPreview extends StatefulWidget {
  const _ImpactPreview({required this.preview, required this.showPrevious});
  final WaiverApplicationPreview preview;
  final bool showPrevious;

  @override
  State<_ImpactPreview> createState() => _ImpactPreviewState();
}

class _ImpactPreviewState extends State<_ImpactPreview> {
  String _filter = 'All', _query = '';
  final _studentScroll = ScrollController();
  @override
  void dispose() {
    _studentScroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final preview = widget.preview;
    final allStudents = preview.students;
    final students = allStudents
        .where(
          (s) =>
              (_filter == 'All' || (_filter == 'Eligible') == s.eligible) &&
              '${s.studentName} ${s.studentId} ${s.sectionName}'
                  .toLowerCase()
                  .contains(_query),
        )
        .toList();
    final theme = Theme.of(context);
    final draft = preview.draft;
    final rule = draft.revoke
        ? 'Remove approved ${preview.adjustmentNoun}'
        : draft.valueType == 'PERCENTAGE'
        ? '${draft.value.toStringAsFixed(2)}% ${preview.adjustmentNoun}'
        : '${_money(draft.value)} ${preview.adjustmentNoun} per student';
    final metrics = [
      _Metric(
        'Eligible students',
        '${preview.eligibleStudents}',
        AppColors.green,
      ),
      _Metric(
        'Skipped students',
        '${preview.skippedStudents}',
        AppColors.muted,
      ),
      _Metric(
        preview.eligibleFeesLabel,
        _money(preview.totalEligibleFees),
        null,
      ),
      if (widget.showPrevious)
        _Metric(
          'Previous ${preview.adjustmentNoun}',
          _money(preview.previousDiscount),
          null,
        ),
      _Metric(
        'Total proposed ${preview.adjustmentNoun}',
        _money(preview.proposedDiscount),
        preview.isSurcharge ? AppColors.amber : AppColors.green,
      ),
      if (widget.showPrevious)
        _Metric(
          'Change in ${preview.adjustmentNoun}',
          _money(preview.discountChange),
          null,
        ),
    ];
    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          preview.templateName,
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '${preview.targetLabel} · ${preview.coverage}',
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 4),
        Text(
          [rule, if (draft.reason.isNotEmpty) draft.reason].join(' · '),
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth >= 620
                ? (widget.showPrevious ? 3 : 4)
                : constraints.maxWidth >= 300
                ? 2
                : 1;
            final width = (constraints.maxWidth - 10 * (columns - 1)) / columns;
            return Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                for (final metric in metrics)
                  SizedBox(width: width, child: metric),
              ],
            );
          },
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: Text('Student impact', style: theme.textTheme.titleMedium),
            ),
            Text('${students.length} shown', style: theme.textTheme.bodySmall),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: ['All', 'Eligible', 'Skipped']
              .map(
                (filter) => ChoiceChip(
                  label: Text(filter),
                  selected: _filter == filter,
                  onSelected: (_) {
                    setState(() => _filter = filter);
                    if (_studentScroll.hasClients) {
                      _studentScroll.jumpTo(0);
                    }
                  },
                ),
              )
              .toList(),
        ),
        if (allStudents.length > 4) ...[
          const SizedBox(height: 8),
          TextField(
            decoration: const InputDecoration(
              hintText: 'Search student or section',
              prefixIcon: Icon(Icons.search),
            ),
            onChanged: (value) {
              setState(() => _query = value.trim().toLowerCase());
              if (_studentScroll.hasClients) {
                _studentScroll.jumpTo(0);
              }
            },
          ),
        ],
      ],
    );
    const empty = Padding(
      padding: EdgeInsets.all(12),
      child: Text('No students in this view.'),
    );
    final border = BoxDecoration(
      border: Border.all(color: theme.colorScheme.outlineVariant),
      borderRadius: BorderRadius.circular(12),
    );
    Widget studentRow(BuildContext context, int index) => _StudentImpactRow(
      key: ValueKey(students[index].studentId),
      student: students[index],
      showPrevious: widget.showPrevious,
      preview: preview,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        heading,
        const SizedBox(height: 8),
        if (students.isEmpty)
          empty
        else
          Container(
            decoration: border,
            constraints: const BoxConstraints(maxHeight: 330),
            child: Scrollbar(
              controller: _studentScroll,
              thumbVisibility: students.length > 3,
              child: ListView.separated(
                controller: _studentScroll,
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                itemCount: students.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: studentRow,
              ),
            ),
          ),
      ],
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric(this.label, this.value, this.color);
  final String label, value;
  final Color? color;
  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 84),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(9),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 4),
        Text(
          value,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            color: color,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    ),
  );
}

class FeeAdjustmentSummary extends StatelessWidget {
  const FeeAdjustmentSummary({
    super.key,
    required this.eligibleLabel,
    required this.eligibleAmount,
    required this.adjustmentLabel,
    required this.adjustmentAmount,
    required this.totalPayable,
    this.isSurcharge = false,
  });

  final String eligibleLabel,
      eligibleAmount,
      adjustmentLabel,
      adjustmentAmount,
      totalPayable;
  final bool isSurcharge;

  static String calculationLabel(
    String adjustment,
    String valueType,
    double value,
  ) {
    if (valueType != 'PERCENTAGE') return '$adjustment (fixed amount)';
    return '$adjustment (${_percentage(value)})';
  }

  Widget _amountRow(
    String label,
    String amount, {
    bool total = false,
    Color? color,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontWeight: total ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            amount,
            textAlign: TextAlign.right,
            style: TextStyle(fontWeight: FontWeight.w700, color: color),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _amountRow(eligibleLabel, eligibleAmount),
      _amountRow(
        adjustmentLabel,
        adjustmentAmount,
        color: isSurcharge ? AppColors.amber : AppColors.green,
      ),
      const Divider(height: 12),
      _amountRow('Total payable', totalPayable, total: true),
    ],
  );
}

class _StudentImpactRow extends StatelessWidget {
  const _StudentImpactRow({
    super.key,
    required this.student,
    required this.showPrevious,
    required this.preview,
  });
  final WaiverStudentImpact student;
  final bool showPrevious;
  final WaiverApplicationPreview preview;

  bool get isSurcharge => preview.isSurcharge;

  @override
  Widget build(BuildContext context) {
    final s = student;
    final adjustmentLabel = preview.draft.revoke
        ? '${preview.adjustmentLabel} removed'
        : FeeAdjustmentSummary.calculationLabel(
            preview.adjustmentLabel,
            preview.draft.valueType,
            preview.draft.value,
          );
    return ExpansionTile(
      tilePadding: const EdgeInsets.symmetric(horizontal: 12),
      title: Row(
        children: [
          Expanded(
            child: Text(
              s.studentName,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          if (s.eligible)
            Text(
              _signedAdjustment(s.proposedDiscount, isSurcharge),
              style: TextStyle(
                color: isSurcharge ? AppColors.amber : AppColors.green,
                fontWeight: FontWeight.w700,
              ),
            )
          else
            const Text('Skipped', style: TextStyle(color: AppColors.muted)),
        ],
      ),
      subtitle: Text(
        '${s.sectionName}${s.reason.isEmpty ? '' : '${s.eligible ? ' · ' : '\n'}${s.reason}'}',
      ),
      childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FeeAdjustmentSummary(
          eligibleLabel: preview.eligibleFeesLabel,
          eligibleAmount: _money(s.eligibleAmount),
          adjustmentLabel: adjustmentLabel,
          adjustmentAmount: showPrevious
              ? '${_money(s.previousDiscount)} → ${_money(s.proposedDiscount)}'
              : _signedAdjustment(s.proposedDiscount, isSurcharge),
          totalPayable: _money(s.proposedPayable),
          isSurcharge: isSurcharge,
        ),
      ],
    );
  }
}

class _ApplicationImpact extends StatefulWidget {
  const _ApplicationImpact({
    required this.application,
    required this.approvalView,
    required this.termLabel,
  });

  final WaiverApplication application;
  final bool approvalView;
  final String termLabel;

  @override
  State<_ApplicationImpact> createState() => _ApplicationImpactState();
}

class _ApplicationImpactState extends State<_ApplicationImpact> {
  final _scroll = ScrollController();
  String _filter = 'All';
  String _query = '';

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.application;
    final preview = app.preview;
    final draft = preview.draft;
    final events = {
      for (final event in app.admissionEvents) event.impact.studentId: event,
    };
    final allStudents =
        [...preview.students, for (final event in events.values) event.impact]
          ..sort(
            (a, b) => a.studentName.toLowerCase().compareTo(
              b.studentName.toLowerCase(),
            ),
          );
    final students = allStudents.where((student) {
      return (_filter == 'All' ||
              (_filter == 'Eligible') == student.eligible) &&
          '${student.studentName} ${student.studentId} ${student.sectionName}'
              .toLowerCase()
              .contains(_query);
    }).toList();
    final theme = Theme.of(context);
    final eligible = app.recordedEligibleStudents;
    final skipped = app.recordedSkippedStudents;
    final rate = draft.valueType == 'PERCENTAGE'
        ? _percentage(draft.value)
        : '${_money(draft.value)} per student';
    final totalLabel =
        'Total ${app.admissionEvents.isNotEmpty
            ? 'applied'
            : app.hasApprovedFinancialSnapshot
            ? 'approved'
            : 'proposed'} ${preview.adjustmentNoun}';
    final scope = draft.targetScope == 'SCHOOL_WIDE'
        ? 'Whole school'
        : preview.targetLabel;
    final adjustmentColor = preview.isSurcharge
        ? AppColors.amber
        : AppColors.green;

    Widget amount(String label, String value, {Color? color}) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: theme.textTheme.bodySmall),
        const SizedBox(height: 3),
        Text(
          value,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
      ],
    );

    final filters = Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        for (final (filter, count) in [
          ('All', eligible + skipped),
          ('Eligible', eligible),
          ('Skipped', skipped),
        ])
          ChoiceChip(
            label: Text('$filter ($count)'),
            selected: _filter == filter,
            onSelected: (_) => setState(() => _filter = filter),
          ),
      ],
    );
    final search = TextField(
      key: const Key('application-student-search'),
      decoration: const InputDecoration(
        hintText: 'Search student or section',
        prefixIcon: Icon(Icons.search),
        isDense: true,
      ),
      onChanged: (value) => setState(() => _query = value.trim().toLowerCase()),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final padding = constraints.maxWidth < 520 ? 16.0 : 24.0;
        final contentWidth = constraints.maxWidth - padding * 2;
        final compact = contentWidth < 540;
        final heading = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    preview.templateName,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _StatusLabel(app, approvalView: widget.approvalView),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              [
                scope,
                preview.coverage,
              ].where((part) => part.isNotEmpty).join(' · '),
            ),
            if (widget.termLabel.isNotEmpty)
              Text(widget.termLabel, style: theme.textTheme.bodySmall),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: amount(
                    draft.revoke ? 'Original amount' : 'Amount',
                    rate,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: amount(
                    totalLabel,
                    _money(app.recordedAdjustmentTotal),
                    color: app.recordedAdjustmentTotal == 0
                        ? AppColors.muted
                        : adjustmentColor,
                  ),
                ),
              ],
            ),
            if (app.isPending && draft.reason.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                'Reason · ${draft.reason}',
                style: theme.textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 14),
            if (allStudents.length > 4 && contentWidth >= 630)
              Row(
                children: [
                  filters,
                  const SizedBox(width: 12),
                  Expanded(child: search),
                ],
              )
            else ...[
              filters,
              if (allStudents.length > 4) ...[
                const SizedBox(height: 8),
                search,
              ],
            ],
          ],
        );

        return Scrollbar(
          controller: _scroll,
          child: CustomScrollView(
            controller: _scroll,
            shrinkWrap: true,
            slivers: [
              SliverPadding(
                padding: EdgeInsets.fromLTRB(padding, 18, padding, 10),
                sliver: SliverToBoxAdapter(child: heading),
              ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(padding, 0, padding, 16),
                sliver: DecoratedSliver(
                  decoration: BoxDecoration(
                    border: Border.all(color: AppColors.border),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  sliver: SliverMainAxisGroup(
                    slivers: [
                      SliverToBoxAdapter(
                        child: _ApplicationStudentColumns(
                          compact: compact,
                          header: true,
                          name: Text(compact ? 'Student / class' : 'Student'),
                          section: compact
                              ? null
                              : const Text('Class / section'),
                          adjustment: Text(
                            preview.adjustmentLabel,
                            textAlign: TextAlign.end,
                          ),
                          payable: const Tooltip(
                            message: 'Total term fees after this adjustment',
                            child: Text('Final fees', textAlign: TextAlign.end),
                          ),
                        ),
                      ),
                      if (students.isEmpty)
                        const SliverToBoxAdapter(
                          child: Padding(
                            padding: EdgeInsets.all(16),
                            child: Text('No students in this view.'),
                          ),
                        )
                      else
                        SliverList.separated(
                          itemCount: students.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (context, index) => _ApplicationStudentRow(
                            key: ValueKey(
                              'application-impact-${students[index].studentId}',
                            ),
                            student: students[index],
                            admissionEvent: events[students[index].studentId],
                            isSurcharge: preview.isSurcharge,
                            compact: compact,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ApplicationStudentColumns extends StatelessWidget {
  const _ApplicationStudentColumns({
    required this.compact,
    required this.name,
    required this.section,
    required this.adjustment,
    required this.payable,
    this.header = false,
  });

  final bool compact, header;
  final Widget name, adjustment, payable;
  final Widget? section;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    decoration: header
        ? const BoxDecoration(
            color: AppColors.background,
            borderRadius: BorderRadius.vertical(top: Radius.circular(10)),
          )
        : null,
    child: DefaultTextStyle.merge(
      style: header
          ? const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppColors.muted,
            )
          : const TextStyle(fontSize: 14),
      child: Row(
        children: [
          Expanded(flex: compact ? 4 : 3, child: name),
          if (section != null) ...[
            const SizedBox(width: 10),
            Expanded(flex: 3, child: section!),
          ],
          const SizedBox(width: 10),
          Expanded(flex: compact ? 3 : 2, child: adjustment),
          const SizedBox(width: 10),
          Expanded(flex: compact ? 3 : 2, child: payable),
        ],
      ),
    ),
  );
}

class _ApplicationStudentRow extends StatelessWidget {
  const _ApplicationStudentRow({
    super.key,
    required this.student,
    required this.isSurcharge,
    required this.compact,
    this.admissionEvent,
  });

  final WaiverStudentImpact student;
  final bool isSurcharge, compact;
  final WaiverAdmissionEvent? admissionEvent;

  @override
  Widget build(BuildContext context) {
    final event = admissionEvent;
    final reason = [
      if (student.reason.isNotEmpty && student.reason != 'Eligible')
        student.reason,
      if (event != null && event.removedBy.isNotEmpty)
        'Removed by ${event.removedBy}',
      if (event != null && event.approvedBy.isNotEmpty)
        'Admission approved by ${event.approvedBy} · ${formatLeaveDateTime(event.approvedAt)}',
    ].join('\n');
    final adjustmentText = Text(
      student.eligible
          ? _signedAdjustment(student.proposedDiscount, isSurcharge)
          : event?.outcome == 'EXEMPTED'
          ? 'Exempted'
          : 'Skipped',
      textAlign: TextAlign.end,
      style: TextStyle(
        fontWeight: FontWeight.w600,
        color: student.proposedDiscount == 0 || !student.eligible
            ? AppColors.muted
            : isSurcharge
            ? AppColors.amber
            : AppColors.green,
      ),
    );
    final name = FeeTableText(
      student.studentName,
      maxLines: 2,
      style: const TextStyle(fontWeight: FontWeight.w600),
    );
    final section = FeeTableText(
      student.sectionName.isEmpty ? '—' : student.sectionName,
      maxLines: 2,
      style: compact
          ? const TextStyle(fontSize: 12, color: AppColors.muted)
          : null,
    );
    return _ApplicationStudentColumns(
      compact: compact,
      name: compact
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [name, const SizedBox(height: 2), section],
            )
          : name,
      section: compact ? null : section,
      adjustment: reason.isEmpty
          ? adjustmentText
          : Tooltip(
              message: reason,
              triggerMode: TooltipTriggerMode.tap,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Flexible(child: adjustmentText),
                  const SizedBox(width: 4),
                  const Icon(
                    Icons.info_outline_rounded,
                    size: 14,
                    color: AppColors.muted,
                  ),
                ],
              ),
            ),
      payable: Text(
        _money(student.proposedPayable),
        key: ValueKey('application-final-fees-${student.studentId}'),
        textAlign: TextAlign.end,
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
    );
  }
}

class WaiverApplicationsContent extends StatelessWidget {
  const WaiverApplicationsContent({
    super.key,
    required this.applications,
    required this.error,
    required this.api,
    required this.schoolId,
    required this.termId,
    required this.templates,
    required this.userId,
    required this.onRefresh,
    this.schoolName = '',
    this.termLabel = '',
  });
  final List<WaiverApplication> applications;
  final Object? error;
  final FeeApiClient api;
  final String schoolId;
  final String schoolName, termLabel;
  final int termId;
  final List<FeeWaiverType> templates;
  final int? userId;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final groups = <String, List<WaiverApplication>>{};
    for (final application in applications) {
      groups.putIfAbsent(application.groupKey, () => []).add(application);
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (error != null) ...[
            Text('Could not load applications. $error'),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: onRefresh,
                child: const Text('Retry'),
              ),
            ),
          ],
          if (groups.isEmpty && error == null)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('No group adjustment applications for this term.'),
            ),
          if (groups.isNotEmpty)
            _GroupApplicationsTable(
              groups: groups.values.toList(),
              onOpen: (app) => _open(context, app),
              onHistory: (app) => _showHistory(context, app),
              onFinancialReport: (app) => _showFinancialReport(context, app),
              onSkippedReport: (app) => showWaiverSkippedStudentsReport(
                context,
                schoolId: schoolId,
                loadApplication: () =>
                    api.getWaiverApplication(schoolId, app.id),
              ),
              onRevise: (app, revoke) => _revise(context, app, revoke),
            ),
        ],
      ),
    );
  }

  Future<void> _revise(
    BuildContext context,
    WaiverApplication app,
    bool revoke,
  ) async {
    if (await showWaiverApplicationForm(
      context,
      api: api,
      schoolId: schoolId,
      termId: termId,
      templates: templates,
      userId: userId,
      previous: app,
      revoke: revoke,
    )) {
      await onRefresh();
    }
  }

  Future<void> _open(BuildContext context, WaiverApplication app) async {
    final changed = await showWaiverApplicationDetails(
      context,
      schoolId: schoolId,
      schoolName: schoolName,
      termLabel: termLabel,
      loadApplication: () => api.getWaiverApplication(schoolId, app.id),
      onDecision: (application, action, reason) async {
        await api.decideWaiverApplication(
          schoolId,
          application.id,
          action,
          application.version,
          reason,
        );
      },
    );
    if (changed) await onRefresh();
  }

  Future<void> _showFinancialReport(
    BuildContext context,
    WaiverApplication app,
  ) => showWaiverFinancialReport(
    context,
    schoolId: schoolId,
    schoolName: schoolName,
    termLabel: termLabel,
    loadApplication: () => api.getWaiverApplication(schoolId, app.id),
  );

  Future<void> _showHistory(BuildContext context, WaiverApplication app) async {
    final action = await showDialog<WaiverApplication>(
      context: context,
      builder: (dialogContext) => _ApplicationDialog(
        title: '${app.preview.adjustmentLabel} change history',
        body: FutureBuilder<List<WaiverApplication>>(
          future: api.getWaiverApplicationHistory(schoolId, app.id),
          builder: (context, snapshot) {
            if (snapshot.hasError) return Text('${snapshot.error}');
            if (!snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            return Column(
              children: [
                for (final revision in snapshot.data!)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      '${revision.changeLabel} ${revision.revisionNumber} · ${revision.statusLabel}',
                    ),
                    subtitle: Text(
                      '${_date(revision.createdAt)} · ${revision.requesterName}\n${_money(revision.preview.previousDiscount)} → ${_money(revision.preview.proposedDiscount)}\n${revision.preview.draft.reason}\n${revision.approverName.isEmpty ? '' : 'Approver ${revision.approverName}'}${revision.decidedAt == null ? '' : ' · ${_date(revision.decidedAt)}'}${revision.decisionReason.isEmpty ? '' : '\n${revision.decisionReason}'}${revision.admissionEvents.isEmpty ? '' : '\nLater admissions · ${revision.admissionAppliedStudents} applied · ${revision.admissionExemptedStudents} exempted · ${_money(revision.recordedAdjustmentTotal)} total'}',
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          key: ValueKey(
                            'waiver-history-financial-report-${revision.id}',
                          ),
                          tooltip:
                              'Financial report for revision ${revision.revisionNumber}',
                          onPressed: () =>
                              _showFinancialReport(dialogContext, revision),
                          icon: const Icon(Icons.description_outlined),
                        ),
                        const Icon(Icons.chevron_right_rounded),
                      ],
                    ),
                    onTap: () => Navigator.pop(dialogContext, revision),
                  ),
              ],
            );
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
    if (action != null && context.mounted) await _open(context, action);
  }
}

enum _GroupApplicationColumn {
  name(FeeTableColumn('Application', 192)),
  type(FeeTableColumn('Type', 96)),
  scope(FeeTableColumn('Scope', 176)),
  fees(FeeTableColumn('Fees', 136)),
  amount(FeeTableColumn('Amount', 160, numeric: true)),
  date(FeeTableColumn('Date', 124)),
  status(FeeTableColumn('Status', 144));

  const _GroupApplicationColumn(this.column);
  final FeeTableColumn column;
}

class _GroupApplicationData {
  const _GroupApplicationData(
    this.current,
    this.active,
    this.pending,
    this.reportVersion,
  );

  factory _GroupApplicationData.fromVersions(List<WaiverApplication> versions) {
    final ordered = [...versions]
      ..sort((a, b) => b.revisionNumber.compareTo(a.revisionNumber));
    final active = ordered.where((app) => app.status == 'ACTIVE').firstOrNull;
    final pending = ordered.where((app) => app.isPending).firstOrNull;
    return _GroupApplicationData(
      pending ?? active ?? ordered.first,
      active,
      pending,
      ordered.where((app) => app.hasApprovedAdjustmentSnapshot).firstOrNull,
    );
  }

  final WaiverApplication current;
  final WaiverApplication? active, pending, reportVersion;
  WaiverApplicationPreview get impact => current.preview;
  DateTime? get date => current.decidedAt ?? current.createdAt;
  String get dateLabel => date == null ? '—' : formatLeaveDate(date);
  String get scopeLabel => impact.draft.targetScope == 'SCHOOL_WIDE'
      ? 'Whole school'
      : impact.targetLabel;

  String get amountLabel => impact.draft.valueType == 'PERCENTAGE'
      ? _percentage(impact.draft.value)
      : '${_money(impact.draft.value)} / student';
}

enum _GroupApplicationAction {
  details,
  financialReport,
  skippedReport,
  revise,
  revoke,
  history,
}

class _GroupApplicationsTable extends StatefulWidget {
  const _GroupApplicationsTable({
    required this.groups,
    required this.onOpen,
    required this.onHistory,
    required this.onFinancialReport,
    required this.onSkippedReport,
    required this.onRevise,
  });

  final List<List<WaiverApplication>> groups;
  final ValueChanged<WaiverApplication> onOpen,
      onHistory,
      onFinancialReport,
      onSkippedReport;
  final void Function(WaiverApplication, bool) onRevise;

  @override
  State<_GroupApplicationsTable> createState() =>
      _GroupApplicationsTableState();
}

class _GroupApplicationsTableState extends State<_GroupApplicationsTable> {
  final _scroll = ScrollController();
  _GroupApplicationColumn _sortColumn = _GroupApplicationColumn.date;
  bool _ascending = false;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  int _compare(_GroupApplicationData a, _GroupApplicationData b) {
    int compareText(String a, String b) =>
        a.toLowerCase().compareTo(b.toLowerCase());
    int compareAmount() {
      final method = a.impact.draft.valueType.compareTo(
        b.impact.draft.valueType,
      );
      return method == 0
          ? a.impact.draft.value.compareTo(b.impact.draft.value)
          : method;
    }

    final result = switch (_sortColumn) {
      _GroupApplicationColumn.name => compareText(
        a.impact.templateName,
        b.impact.templateName,
      ),
      _GroupApplicationColumn.type => compareText(
        a.impact.adjustmentLabel,
        b.impact.adjustmentLabel,
      ),
      _GroupApplicationColumn.scope => compareText(a.scopeLabel, b.scopeLabel),
      _GroupApplicationColumn.fees => compareText(
        a.impact.coverage,
        b.impact.coverage,
      ),
      _GroupApplicationColumn.amount => compareAmount(),
      _GroupApplicationColumn.date =>
        (a.date?.millisecondsSinceEpoch ?? 0).compareTo(
          b.date?.millisecondsSinceEpoch ?? 0,
        ),
      _GroupApplicationColumn.status => compareText(
        a.current.statusLabel,
        b.current.statusLabel,
      ),
    };
    return _ascending ? result : -result;
  }

  @override
  Widget build(BuildContext context) {
    final rows = widget.groups.map(_GroupApplicationData.fromVersions).toList()
      ..sort(_compare);
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(12),
      ),
      clipBehavior: Clip.antiAlias,
      child: FeeActivityTable(
        key: const Key('group-applications-table'),
        columns: [
          for (final column in _GroupApplicationColumn.values) column.column,
        ],
        rows: [for (final row in rows) _row(row)],
        scrollController: _scroll,
        sortColumn: _sortColumn.index,
        ascending: _ascending,
        actionWidth: 104,
        rowHeight: 54,
        onSort: (index, ascending) => setState(() {
          _sortColumn = _GroupApplicationColumn.values[index];
          _ascending = ascending;
        }),
      ),
    );
  }

  DataRow _row(_GroupApplicationData row) {
    final current = row.current;
    final impact = row.impact;
    final active = row.active;
    final reportVersion = row.reportVersion;
    return DataRow(
      key: ValueKey('group-application-${current.groupKey}'),
      onSelectChanged: (_) => widget.onOpen(current),
      cells: [
        DataCell(
          FeeTableText(
            impact.templateName,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
        DataCell(FeeTableText(impact.adjustmentLabel)),
        DataCell(FeeTableText(row.scopeLabel)),
        DataCell(FeeTableText(impact.coverage)),
        DataCell(
          FeeTableText(
            row.amountLabel,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: current.isPending
                  ? AppColors.amber
                  : current.status != 'ACTIVE'
                  ? AppColors.muted
                  : impact.isSurcharge
                  ? AppColors.amber
                  : AppColors.green,
            ),
          ),
        ),
        DataCell(FeeTableText(row.dateLabel)),
        DataCell(_StatusLabel(current)),
        DataCell(
          PopupMenuButton<_GroupApplicationAction>(
            key: ValueKey('waiver-actions-${current.id}'),
            tooltip: 'Actions for ${impact.templateName}',
            onSelected: (action) {
              switch (action) {
                case _GroupApplicationAction.details:
                  widget.onOpen(current);
                case _GroupApplicationAction.financialReport:
                  widget.onFinancialReport(current);
                case _GroupApplicationAction.skippedReport:
                  widget.onSkippedReport(reportVersion!);
                case _GroupApplicationAction.revise:
                  widget.onRevise(active!, false);
                case _GroupApplicationAction.revoke:
                  widget.onRevise(active!, true);
                case _GroupApplicationAction.history:
                  widget.onHistory(current);
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(
                value: _GroupApplicationAction.details,
                child: Text('View details'),
              ),
              PopupMenuItem(
                key: ValueKey('waiver-financial-report-${current.id}'),
                value: _GroupApplicationAction.financialReport,
                child: const Text('Financial report'),
              ),
              if (reportVersion != null)
                PopupMenuItem(
                  key: ValueKey('waiver-skipped-report-${reportVersion.id}'),
                  value: _GroupApplicationAction.skippedReport,
                  child: Text(
                    reportVersion.id == current.id
                        ? 'Skipped students (${reportVersion.recordedSkippedStudents})'
                        : 'Skipped at revision ${reportVersion.revisionNumber} (${reportVersion.recordedSkippedStudents})',
                  ),
                ),
              if (active != null &&
                  active.canRevise &&
                  row.pending == null) ...[
                const PopupMenuItem(
                  value: _GroupApplicationAction.revise,
                  child: Text('Revise'),
                ),
                const PopupMenuItem(
                  value: _GroupApplicationAction.revoke,
                  child: Text('Revoke'),
                ),
              ],
              const PopupMenuItem(
                value: _GroupApplicationAction.history,
                child: Text('History'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _StatusLabel extends StatelessWidget {
  const _StatusLabel(this.application, {this.approvalView = false});
  final WaiverApplication application;
  final bool approvalView;
  @override
  Widget build(BuildContext context) {
    final approved = approvalView && application.hasApprovedFinancialSnapshot;
    final color = application.isPending
        ? AppColors.amber
        : approved || application.status == 'ACTIVE'
        ? AppColors.green
        : AppColors.muted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        approved ? 'Approved' : application.statusLabel,
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.w600,
          fontSize: 12,
        ),
      ),
    );
  }
}

Future<bool> showWaiverApplicationDetails(
  BuildContext context, {
  required String schoolId,
  required Future<WaiverApplication> Function() loadApplication,
  Future<void> Function(WaiverApplication, String, String)? onDecision,
  String schoolName = '',
  String termLabel = '',
  bool approvalView = false,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (_) => _ApplicationDetails(
        schoolId: schoolId,
        schoolName: schoolName,
        termLabel: termLabel,
        loadApplication: loadApplication,
        onDecision: onDecision,
        approvalView: approvalView,
      ),
    ) ??
    false;

class _ApplicationDetails extends StatefulWidget {
  const _ApplicationDetails({
    required this.schoolId,
    required this.schoolName,
    required this.termLabel,
    required this.loadApplication,
    required this.onDecision,
    required this.approvalView,
  });
  final String schoolId;
  final String schoolName, termLabel;
  final Future<WaiverApplication> Function() loadApplication;
  final Future<void> Function(WaiverApplication, String, String)? onDecision;
  final bool approvalView;
  @override
  State<_ApplicationDetails> createState() => _ApplicationDetailsState();
}

class _ApplicationDetailsState extends State<_ApplicationDetails> {
  late Future<WaiverApplication> _application = widget.loadApplication();
  bool _busy = false;
  String? _error;

  Future<void> _decide(WaiverApplication application, String action) async {
    String reason = '';
    if (action != 'APPROVE') {
      var decisionReason = '';
      final result = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(
            action == 'REJECT' ? 'Reject application' : 'Withdraw application',
          ),
          content: TextField(
            onChanged: (value) => decisionReason = value,
            autofocus: true,
            maxLines: 3,
            decoration: const InputDecoration(labelText: 'Reason'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (decisionReason.trim().isNotEmpty) {
                  Navigator.pop(context, decisionReason.trim());
                }
              },
              child: const Text('Confirm'),
            ),
          ],
        ),
      );
      if (result == null || !mounted) return;
      reason = result;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onDecision!(application, action, reason);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '$error';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<WaiverApplication>(
    future: _application,
    builder: (context, snapshot) {
      final app = snapshot.data;
      final canDecide = widget.onDecision != null && app?.isPending == true;
      return _ApplicationDialog(
        title:
            '${app?.preview.adjustmentLabel ?? 'Group adjustment'} ${app?.changeLabel.toLowerCase() ?? 'application'} details',
        scrollableBody: app != null,
        footer: app == null ? null : _ApplicationDecision(application: app),
        error: _error,
        body: app == null
            ? snapshot.hasError
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${snapshot.error}'),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: () => setState(() {
                            _application = widget.loadApplication();
                          }),
                          icon: const Icon(Icons.refresh),
                          label: const Text('Retry'),
                        ),
                      ],
                    )
                  : const Center(child: CircularProgressIndicator())
            : _ApplicationImpact(
                application: app,
                approvalView: widget.approvalView,
                termLabel: widget.termLabel,
              ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.pop(context),
            child: const Text('Close'),
          ),
          if (app != null)
            OutlinedButton.icon(
              key: const Key('waiver-detail-financial-report'),
              onPressed: _busy
                  ? null
                  : () => showWaiverFinancialReport(
                      context,
                      schoolId: widget.schoolId,
                      schoolName: widget.schoolName,
                      termLabel: widget.termLabel,
                      loadApplication: () async => app,
                    ),
              icon: const Icon(Icons.description_outlined),
              label: const Text('Financial report'),
            ),
          if (app?.hasApprovedAdjustmentSnapshot == true)
            OutlinedButton.icon(
              key: const Key('waiver-detail-skipped-report'),
              onPressed: _busy
                  ? null
                  : () => showWaiverSkippedStudentsReport(
                      context,
                      schoolId: widget.schoolId,
                      loadApplication: () async => app!,
                    ),
              icon: const Icon(Icons.list_alt_outlined),
              label: const Text('Skipped report'),
            ),
          if (canDecide && app!.creatorOwned)
            OutlinedButton(
              onPressed: _busy ? null : () => _decide(app, 'WITHDRAW'),
              child: const Text('Withdraw'),
            ),
          if (canDecide && app!.canApprove) ...[
            OutlinedButton(
              onPressed: _busy ? null : () => _decide(app, 'REJECT'),
              child: const Text('Reject'),
            ),
            FilledButton(
              onPressed: _busy ? null : () => _decide(app, 'APPROVE'),
              child: const Text('Approve'),
            ),
          ],
        ],
      );
    },
  );
}

class _ApplicationDecision extends StatelessWidget {
  const _ApplicationDecision({required this.application});

  final WaiverApplication application;

  @override
  Widget build(BuildContext context) {
    final app = application;
    final decision = switch (app.status) {
      'ACTIVE' || 'SUPERSEDED' || 'REVOKED' => 'Approved by',
      'REJECTED' => 'Rejected by',
      'CANCELLED' => 'Withdrawn by',
      _ => 'Approver',
    };
    final person = app.status == 'CANCELLED'
        ? app.requesterName
        : app.approverName;
    final style = Theme.of(context).textTheme.bodySmall;
    Widget stamp(String label, String name, DateTime? date, String reason) =>
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Flexible(
                  child: Text(
                    '$label ${name.isEmpty ? '—' : name}',
                    style: style?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                if (reason.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  Tooltip(
                    message: reason,
                    triggerMode: TooltipTriggerMode.tap,
                    child: const Icon(
                      Icons.info_outline_rounded,
                      size: 15,
                      color: AppColors.muted,
                    ),
                  ),
                ],
              ],
            ),
            if (date != null) Text(formatLeaveDateTime(date), style: style),
          ],
        );

    final requester = stamp(
      'Requested by',
      app.requesterName,
      app.createdAt,
      app.isPending ? '' : app.preview.draft.reason,
    );
    final approver = stamp(
      decision,
      person,
      app.decidedAt,
      app.decisionReason == app.preview.draft.reason ? '' : app.decisionReason,
    );
    return LayoutBuilder(
      key: const Key('waiver-application-decision'),
      builder: (context, constraints) => constraints.maxWidth < 440
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [requester, const SizedBox(height: 8), approver],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: requester),
                const SizedBox(width: 14),
                Expanded(child: approver),
              ],
            ),
    );
  }
}
