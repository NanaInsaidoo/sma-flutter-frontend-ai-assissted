import '../../common/public_id.dart';
import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../domain/guardian_directory.dart';

/// The full directory is searchable in memory; only visible rows build widgets.
class GuardianDirectorySearch extends StatefulWidget {
  const GuardianDirectorySearch({
    super.key,
    required this.directory,
    required this.onSelected,
  });

  final SchoolGuardianDirectory directory;
  final ValueChanged<GuardianDirectoryHousehold> onSelected;

  @override
  State<GuardianDirectorySearch> createState() =>
      _GuardianDirectorySearchState();
}

class _GuardianDirectorySearchState extends State<GuardianDirectorySearch> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  late List<GuardianDirectoryHousehold> _visible;

  @override
  void initState() {
    super.initState();
    _visible = widget.directory.households;
  }

  @override
  void didUpdateWidget(covariant GuardianDirectorySearch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.directory != widget.directory) _filter(_search.text);
  }

  void _filter(String value) {
    _visible = widget.directory.households
        .where((household) => household.matches(value))
        .toList();
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final count = _visible.length;
    final searching = _search.text.trim().isNotEmpty;
    final resultLabel = '$count ${count == 1 ? 'result' : 'results'}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('guardian-directory-search'),
          controller: _search,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            labelText: 'Search households',
            hintText: 'Household name, guardian, phone or ID',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: _search.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear search',
                    onPressed: () {
                      _search.clear();
                      setState(() => _filter(''));
                    },
                    icon: const Icon(Icons.close_rounded, size: 19),
                  ),
          ),
          onChanged: (value) => setState(() => _filter(value)),
        ),
        const SizedBox(height: 20),
        Semantics(
          liveRegion: true,
          child: Text(
            searching ? '$resultLabel found' : resultLabel,
            style: const TextStyle(
              color: AppColors.text,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: _visible.isEmpty
              ? Align(
                  alignment: Alignment.topCenter,
                  child: _DirectoryEmptyState(searching: searching),
                )
              : ListView.builder(
                  key: const Key('guardian-directory-list'),
                  controller: _scroll,
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  itemCount: count,
                  itemBuilder: (context, index) {
                    final household = _visible[index];
                    return _DirectoryRow(
                      key: ValueKey('directory-${household.key}'),
                      household: household,
                      contact: household.contactFor(_search.text),
                      first: index == 0,
                      last: index == count - 1,
                      onTap: () => widget.onSelected(household),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _DirectoryRow extends StatelessWidget {
  const _DirectoryRow({
    super.key,
    required this.household,
    required this.contact,
    required this.first,
    required this.last,
    required this.onTap,
  });

  final GuardianDirectoryHousehold household;
  final GuardianDirectoryEntry contact;
  final bool first;
  final bool last;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final linked = household.id != null;
    final count = household.studentCount;
    final radius = BorderRadius.vertical(
      top: first ? const Radius.circular(14) : Radius.zero,
      bottom: last ? const Radius.circular(14) : Radius.zero,
    );
    final reference = household.publicId.isEmpty
        ? '#${household.id}'
        : displayPublicId(household.publicId);
    final metadata = linked
        ? 'Household $reference · $count ${count == 1 ? 'student' : 'students'}'
        : 'Guardian without a linked household';
    return Material(
      color: Colors.white,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: radius),
      child: InkWell(
        onTap: onTap,
        hoverColor: AppColors.greenSoft.withValues(alpha: .65),
        focusColor: AppColors.greenSoft,
        child: Container(
          constraints: const BoxConstraints(minHeight: 75),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            border: Border(
              top: first
                  ? const BorderSide(color: AppColors.border)
                  : BorderSide.none,
              bottom: const BorderSide(color: AppColors.border),
              left: const BorderSide(color: AppColors.border),
              right: const BorderSide(color: AppColors.border),
            ),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final compact = constraints.maxWidth < 520;
              final meta = Text(
                metadata,
                style: const TextStyle(color: Color(0xFF526071), fontSize: 12),
              );
              return Row(
                children: [
                  Container(
                    width: 39,
                    height: 39,
                    decoration: BoxDecoration(
                      color: AppColors.greenSoft,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      linked
                          ? Icons.home_outlined
                          : Icons.person_outline_rounded,
                      color: const Color(0xFF226F63),
                      size: 21,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          household.name,
                          style: const TextStyle(
                            color: AppColors.navy,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (contact.name != household.name ||
                            contact.phone.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            [
                              contact.name,
                              contact.phone,
                            ].where((value) => value.isNotEmpty).join(' · '),
                            style: const TextStyle(
                              color: Color(0xFF526071),
                              fontSize: 13,
                            ),
                          ),
                        ],
                        if (contact.id != household.primary.id) ...[
                          const SizedBox(height: 3),
                          Text(
                            'Primary guardian: ${household.primary.name}',
                            style: const TextStyle(
                              color: Color(0xFF526071),
                              fontSize: 12,
                            ),
                          ),
                        ],
                        if (compact) ...[const SizedBox(height: 3), meta],
                      ],
                    ),
                  ),
                  if (!compact) ...[const SizedBox(width: 20), meta],
                  const SizedBox(width: 12),
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: Color(0xFF226F63),
                    size: 22,
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _DirectoryEmptyState extends StatelessWidget {
  const _DirectoryEmptyState({required this.searching});

  final bool searching;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(24),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: AppColors.border),
    ),
    child: Text(
      searching
          ? 'No matching guardian or household. Try another name, phone number or ID.'
          : 'No households or guardians have been added yet.',
      textAlign: TextAlign.center,
      style: const TextStyle(color: Color(0xFF526071)),
    ),
  );
}
