import 'package:flutter/material.dart';

import 'display_formatters.dart';

class ApproverOption<T extends Object> {
  const ApproverOption({
    required this.value,
    required this.name,
    this.role = '',
  });

  final T value;
  final String name;
  final String role;

  String get roleLabel => role.trim().isEmpty ? '' : displayRoleName(role);
  String get label => roleLabel.isEmpty ? name : '$name · $roleLabel';
}

List<ApproverOption<String>> usernameApproverOptions(
  Iterable<Map<String, dynamic>> people,
) => people
    .map((person) {
      final username = '${person['username'] ?? ''}'.trim();
      return ApproverOption(
        value: username,
        name: '${person['name'] ?? username}'.trim(),
        role: '${person['role'] ?? ''}',
      );
    })
    .where((person) => person.value.isNotEmpty)
    .toList();

/// Single-approver field with the same validation and value semantics as other
/// form fields. The selection list expands in the form's scrollable content.
class ApproverFormField<T extends Object> extends FormField<T> {
  ApproverFormField({
    super.key,
    T? value,
    required List<ApproverOption<T>> options,
    required ValueChanged<T?>? onChanged,
    InputDecoration decoration = const InputDecoration(labelText: 'Approver'),
    super.validator,
  }) : super(
         autovalidateMode: AutovalidateMode.onUserInteraction,
         initialValue: options.any((option) => option.value == value)
             ? value
             : null,
         enabled: onChanged != null && options.isNotEmpty,
         builder: (state) => ApproverPicker<T>(
           options: options,
           selected: {if (state.value != null) state.value!},
           decoration: decoration.copyWith(
             errorText: state.errorText ?? decoration.errorText,
           ),
           onChanged: onChanged == null
               ? null
               : (selected, _) {
                   state.didChange(selected);
                   onChanged(selected);
                 },
         ),
       );

  @override
  FormFieldState<T> createState() => _ApproverFormFieldState<T>();
}

class _ApproverFormFieldState<T extends Object> extends FormFieldState<T> {
  @override
  void didUpdateWidget(covariant ApproverFormField<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialValue != widget.initialValue) {
      setValue(widget.initialValue);
    }
  }
}

class ApproverPicker<T extends Object> extends StatefulWidget {
  const ApproverPicker({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
    this.multiple = false,
    this.decoration,
    this.triggerKey,
  });

  final List<ApproverOption<T>> options;
  final Set<T> selected;
  final void Function(T value, bool checked)? onChanged;
  final bool multiple;
  final InputDecoration? decoration;
  final Key? triggerKey;

  @override
  State<ApproverPicker<T>> createState() => _ApproverPickerState<T>();
}

class _ApproverPickerState<T extends Object> extends State<ApproverPicker<T>> {
  static const _visibleRows = 4;
  static const _listHeight = 288.0;
  final _searchController = TextEditingController();
  final _listController = ScrollController();
  bool _expanded = false;
  bool _focused = false;
  String _query = '';

  bool get _enabled => widget.onChanged != null && widget.options.isNotEmpty;

  @override
  void dispose() {
    _searchController.dispose();
    _listController.dispose();
    super.dispose();
  }

  void _toggle() {
    if (!_expanded) FocusScope.of(context).unfocus();
    setState(() {
      _expanded = !_expanded;
      if (!_expanded) {
        _searchController.clear();
        _query = '';
      }
    });
  }

  void _search(String value) {
    setState(() => _query = value.trim().toLowerCase());
    if (_listController.hasClients) _listController.jumpTo(0);
  }

  void _choose(T value, bool checked) {
    if (!widget.multiple) _toggle();
    widget.onChanged?.call(value, checked);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final selected = widget.options
        .where((option) => widget.selected.contains(option.value))
        .toList();
    final selectedValue = selected.isEmpty ? null : selected.first.value;
    final label = switch (selected.length) {
      0 =>
        widget.decoration?.hintText ??
            (widget.multiple
                ? 'Choose one or more approvers'
                : 'Choose approver'),
      1 => widget.multiple ? selected.first.name : selected.first.label,
      _ => '${selected.length} approvers selected',
    };
    final matching = widget.options.where((person) {
      return person.name.toLowerCase().contains(_query) ||
          person.roleLabel.toLowerCase().contains(_query);
    }).toList();

    Widget approverTile(ApproverOption<T> person) {
      final isSelected = widget.selected.contains(person.value);
      final title = Text(person.name);
      final subtitle = person.roleLabel.isEmpty
          ? null
          : Text(person.roleLabel, style: theme.textTheme.bodySmall);
      final selectedColor = theme.colorScheme.primary.withValues(alpha: 0.08);
      if (widget.multiple) {
        return CheckboxListTile(
          key: ValueKey(person.value),
          controlAffinity: ListTileControlAffinity.leading,
          value: isSelected,
          onChanged: (checked) => _choose(person.value, checked == true),
          selected: isSelected,
          selectedTileColor: selectedColor,
          title: title,
          subtitle: subtitle,
        );
      }
      return RadioListTile<T>(
        key: ValueKey(person.value),
        controlAffinity: ListTileControlAffinity.leading,
        value: person.value,
        groupValue: selectedValue,
        onChanged: (value) {
          if (value != null) _choose(value, true);
        },
        selected: isSelected,
        selectedTileColor: selectedColor,
        title: title,
        subtitle: subtitle,
      );
    }

    final expanded = _expanded && _enabled;
    final decoration = widget.decoration;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (decoration == null)
          OutlinedButton(
            key: widget.triggerKey,
            onPressed: _enabled ? _toggle : null,
            style: OutlinedButton.styleFrom(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(9),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            ),
            child: Row(
              children: [
                Expanded(child: Text(label, overflow: TextOverflow.ellipsis)),
                Icon(expanded ? Icons.expand_less : Icons.expand_more),
              ],
            ),
          )
        else
          InkWell(
            key: widget.triggerKey,
            borderRadius: BorderRadius.circular(9),
            onTap: _enabled ? _toggle : null,
            onFocusChange: (focused) => setState(() => _focused = focused),
            child: InputDecorator(
              decoration: decoration.copyWith(
                enabled: _enabled,
                floatingLabelBehavior: FloatingLabelBehavior.always,
                suffixIcon: Icon(
                  expanded ? Icons.expand_less : Icons.expand_more,
                ),
              ),
              isFocused: _enabled && (expanded || _focused),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: selected.isEmpty || !_enabled
                    ? theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      )
                    : theme.textTheme.bodyLarge,
              ),
            ),
          ),
        if (expanded) ...[
          const SizedBox(height: 8),
          if (widget.options.length > _visibleRows) ...[
            TextField(
              key: const Key('approver-picker-search'),
              controller: _searchController,
              onChanged: _search,
              decoration: InputDecoration(
                hintText: 'Search by name or role',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear search',
                        onPressed: () {
                          _searchController.clear();
                          _search('');
                        },
                        icon: const Icon(Icons.close_rounded),
                      ),
              ),
            ),
            const SizedBox(height: 8),
          ],
          if (matching.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('No approvers match your search.'),
            )
          else
            Material(
              key: const Key('approver-picker-list'),
              color: theme.colorScheme.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(9),
                side: BorderSide(color: theme.colorScheme.outlineVariant),
              ),
              clipBehavior: Clip.antiAlias,
              child: matching.length <= _visibleRows
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: matching.map(approverTile).toList(),
                    )
                  : SizedBox(
                      height: _listHeight,
                      child: Scrollbar(
                        controller: _listController,
                        thumbVisibility: true,
                        child: ListView.builder(
                          controller: _listController,
                          itemCount: matching.length,
                          itemBuilder: (context, index) =>
                              approverTile(matching[index]),
                        ),
                      ),
                    ),
            ),
        ],
      ],
    );
  }
}
