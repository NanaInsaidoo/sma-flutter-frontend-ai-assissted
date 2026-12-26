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
/// form fields. The picker can expand inline or open a separate search panel.
class ApproverFormField<T extends Object> extends FormField<T> {
  ApproverFormField({
    super.key,
    T? value,
    required List<ApproverOption<T>> options,
    required ValueChanged<T?>? onChanged,
    InputDecoration decoration = const InputDecoration(labelText: 'Approver'),
    bool openInPopup = false,
    super.validator,
  }) : super(
         autovalidateMode: AutovalidateMode.onUserInteraction,
         initialValue: options.any((option) => option.value == value)
             ? value
             : null,
         enabled: onChanged != null && options.isNotEmpty,
         builder: (state) => ApproverPicker<T>(
           options: options,
           openInPopup: openInPopup,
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
    this.openInPopup = false,
    this.decoration,
    this.triggerKey,
  });

  final List<ApproverOption<T>> options;
  final Set<T> selected;
  final void Function(T value, bool checked)? onChanged;
  final bool multiple;
  final bool openInPopup;
  final InputDecoration? decoration;
  final Key? triggerKey;

  @override
  State<ApproverPicker<T>> createState() => _ApproverPickerState<T>();
}

class _ApproverPickerState<T extends Object> extends State<ApproverPicker<T>> {
  bool _expanded = false;
  bool _focused = false;
  bool get _enabled => widget.onChanged != null && widget.options.isNotEmpty;
  bool get _popup => widget.openInPopup && !widget.multiple;

  Future<void> _toggle() async {
    if (!_expanded) FocusScope.of(context).unfocus();
    if (!_popup) {
      setState(() => _expanded = !_expanded);
      return;
    }
    final phone = MediaQuery.sizeOf(context).width < 600;
    Widget panel(BuildContext context) {
      final media = MediaQuery.of(context);
      final available = media.size.height - media.viewInsets.bottom;
      return Padding(
        padding: EdgeInsets.only(bottom: phone ? media.viewInsets.bottom : 0),
        child: SafeArea(
          top: false,
          child: SizedBox(
            width: 460,
            height: (available * .8).clamp(0.0, 540.0),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          widget.decoration?.labelText ?? 'Select approver',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close approver picker',
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                  Expanded(
                    child: _ApproverList<T>(
                      picker: widget,
                      popup: true,
                      onChoose: (value, _) => Navigator.pop(context, value),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final selection = phone
        ? showModalBottomSheet<T>(
            context: context,
            isScrollControlled: true,
            useSafeArea: true,
            builder: panel,
          )
        : showDialog<T>(
            context: context,
            builder: (context) => Dialog(child: panel(context)),
          );
    final chosen = await selection;
    if (mounted &&
        chosen != null &&
        widget.options.any((person) => person.value == chosen)) {
      widget.onChanged?.call(chosen, true);
    }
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
    final label = switch (selected.length) {
      0 =>
        widget.decoration?.hintText ??
            (widget.multiple
                ? 'Choose one or more approvers'
                : 'Choose approver'),
      1 => widget.multiple ? selected.first.name : selected.first.label,
      _ => '${selected.length} approvers selected',
    };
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
                  _popup
                      ? Icons.search_rounded
                      : expanded
                      ? Icons.expand_less
                      : Icons.expand_more,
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
          _ApproverList<T>(picker: widget, onChoose: _choose),
        ],
      ],
    );
  }
}

class _ApproverList<T extends Object> extends StatefulWidget {
  const _ApproverList({
    required this.picker,
    required this.onChoose,
    this.popup = false,
  });

  final ApproverPicker<T> picker;
  final bool popup;
  final void Function(T, bool) onChoose;

  @override
  State<_ApproverList<T>> createState() => _ApproverListState<T>();
}

class _ApproverListState<T extends Object> extends State<_ApproverList<T>> {
  static const _visibleRows = 4;
  static const _listHeight = 288.0;
  final _searchController = TextEditingController();
  final _listController = ScrollController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    _listController.dispose();
    super.dispose();
  }

  void _search(String value) {
    setState(() => _query = value.trim().toLowerCase());
    if (_listController.hasClients) _listController.jumpTo(0);
  }

  @override
  Widget build(BuildContext context) {
    final picker = widget.picker;
    final theme = Theme.of(context);
    final selectedValue = picker.selected.firstOrNull;
    final matching = picker.options.where((person) {
      return person.name.toLowerCase().contains(_query) ||
          person.roleLabel.toLowerCase().contains(_query);
    }).toList();

    Widget approverTile(ApproverOption<T> person) {
      final isSelected = picker.selected.contains(person.value);
      final title = Text(person.name);
      final subtitle = person.roleLabel.isEmpty
          ? null
          : Text(person.roleLabel, style: theme.textTheme.bodySmall);
      final selectedColor = theme.colorScheme.primary.withValues(alpha: 0.08);
      if (picker.multiple) {
        return CheckboxListTile(
          key: ValueKey(person.value),
          controlAffinity: ListTileControlAffinity.leading,
          value: isSelected,
          onChanged: (checked) =>
              widget.onChoose(person.value, checked == true),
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
          if (value != null) widget.onChoose(value, true);
        },
        selected: isSelected,
        selectedTileColor: selectedColor,
        title: title,
        subtitle: subtitle,
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.popup || picker.options.length > _visibleRows) ...[
          TextField(
            key: const Key('approver-picker-search'),
            controller: _searchController,
            autofocus: widget.popup && MediaQuery.sizeOf(context).width >= 600,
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
        if (widget.popup)
          Expanded(
            child: matching.isEmpty
                ? const Center(child: Text('No approvers match your search.'))
                : Scrollbar(
                    controller: _listController,
                    thumbVisibility: matching.length > _visibleRows,
                    child: ListView.builder(
                      controller: _listController,
                      itemCount: matching.length,
                      itemBuilder: (context, index) =>
                          approverTile(matching[index]),
                    ),
                  ),
          )
        else if (matching.isEmpty)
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
    );
  }
}
