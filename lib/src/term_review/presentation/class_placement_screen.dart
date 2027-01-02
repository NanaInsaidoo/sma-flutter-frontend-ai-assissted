import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show mapEquals;

import '../../theme/app_theme.dart';

typedef ReviewedPlacements = ({Map<String, int> sections, int version});

class ClassPlacementScreen extends StatefulWidget {
  const ClassPlacementScreen({
    super.key,
    required this.termName,
    required this.load,
    required this.saveDraft,
    this.practice = false,
    this.setupOnly = false,
  });

  final String termName;
  final bool practice;
  final bool setupOnly;
  final Future<Map<String, dynamic>> Function() load;
  final Future<int> Function(int version, Map<String, int> sections) saveDraft;

  @override
  State<ClassPlacementScreen> createState() => _ClassPlacementScreenState();
}

typedef _Pupil = ({String id, String name, String currentClass, int initial});
typedef _Section = ({int id, String name, int? capacity, bool feesReady});

class _Grade {
  _Grade(Map<String, dynamic> data)
    : name = data['name'] as String,
      sections = [
        for (final s in data['sections'] as List)
          (
            id: s['id'] as int,
            name: s['name'] as String,
            capacity: s['capacity'] as int?,
            feesReady: s['feesReady'] == true,
          ),
      ],
      pupils = [
        for (final p in data['students'] as List)
          (
            id: p['id'] as String,
            name: p['name'] as String,
            currentClass: p['currentClass'] as String,
            initial: p['sectionId'] as int,
          ),
      ];

  final String name;
  final List<_Section> sections;
  final List<_Pupil> pupils;
}

class _ClassPlacementScreenState extends State<ClassPlacementScreen> {
  final search = TextEditingController();
  final positions = <String, int>{};
  final counts = <int, int>{};
  final history = <({int grade, _Pupil pupil, int previous})>[];
  late Future<List<_Grade>> loading;
  int selected = 0;
  int graduates = 0;
  bool feesDeferred = false;
  int version = 0;
  bool saving = false;
  String? draftWarning;
  Map<String, int> savedPositions = {};
  bool get dirty => !mapEquals(savedPositions, positions);

  @override
  void initState() {
    super.initState();
    loading = load();
  }

  Future<List<_Grade>> load() async {
    final data = await widget.load();
    final grades = (data['classes'] as List)
        .map((g) => _Grade(g as Map<String, dynamic>))
        .toList();
    graduates = data['graduates'] as int;
    feesDeferred = data['feesDeferred'] == true;
    version = data['draftVersion'] as int? ?? 0;
    draftWarning = data['draftWarning'] as String?;
    final draft = data['draftSections'] as Map?;
    positions.clear();
    counts.clear();
    for (final grade in grades) {
      for (final pupil in grade.pupils) {
        final section = draft?[pupil.id] as int? ?? pupil.initial;
        positions[pupil.id] = section;
        counts.update(section, (n) => n + 1, ifAbsent: () => 1);
      }
    }
    savedPositions = Map.of(positions);
    final first = grades.indexWhere(
      (g) => g.pupils.isNotEmpty && g.sections.length > 1,
    );
    if (first >= 0) selected = first;
    return grades;
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  String pupilCount(int total) => '$total ${total == 1 ? 'pupil' : 'pupils'}';

  int count(_Section section) => counts[section.id] ?? 0;

  void assign(String id, int target) {
    counts[positions[id]!] = counts[positions[id]!]! - 1;
    counts.update(target, (n) => n + 1, ifAbsent: () => 1);
    positions[id] = target;
  }

  bool full(_Section section) =>
      section.capacity != null && count(section) >= section.capacity!;
  String spaces(_Section section) {
    if (section.capacity == null) return 'No capacity limit';
    final remaining = section.capacity! - count(section);
    return remaining <= 0 ? 'Full' : '$remaining available';
  }

  void move(_Pupil pupil, _Section target) {
    if (saving || positions[pupil.id] == target.id || full(target)) return;
    setState(() {
      history.add((
        grade: selected,
        pupil: pupil,
        previous: positions[pupil.id]!,
      ));
      assign(pupil.id, target.id);
    });
  }

  void undo() {
    if (saving) return;
    setState(() {
      final last = history.removeLast();
      selected = last.grade;
      search.clear();
      assign(last.pupil.id, last.previous);
    });
  }

  Future<void> save({bool returnToSetup = false}) async {
    if (saving) return;
    final snapshot = Map.of(positions);
    setState(() => saving = true);
    try {
      final savedVersion = await widget.saveDraft(version, snapshot);
      if (!mounted) return;
      setState(() {
        version = savedVersion;
        savedPositions = snapshot;
        draftWarning = null;
      });
      if (returnToSetup && !dirty) Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error.toString().replaceFirst('Exception: ', '')),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.background,
    appBar: AppBar(
      title: Text(
        widget.practice
            ? 'Placement practice · ${widget.termName}'
            : 'Class placements · ${widget.termName}',
      ),
    ),
    body: FutureBuilder<List<_Grade>>(
      future: loading,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(snapshot.error.toString().replaceFirst('Exception: ', '')),
                TextButton(
                  onPressed: () => setState(() {
                    loading = load();
                  }),
                  child: const Text('Retry'),
                ),
              ],
            ),
          );
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        return board(snapshot.requireData);
      },
    ),
  );

  Widget board(List<_Grade> grades) {
    final grade = grades.isEmpty ? null : grades[selected];
    final sections = grades
        .expand((g) => g.sections)
        .where((s) => count(s) > 0);
    final missing = widget.practice
        ? 0
        : sections.where((s) => !s.feesReady).length;
    final changes = grades
        .expand((g) => g.pupils)
        .where((p) => positions[p.id] != p.initial)
        .length;
    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (grade != null) ...[
                  Wrap(
                    spacing: 16,
                    runSpacing: 12,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        width: 280,
                        child: DropdownButtonFormField<int>(
                          key: ValueKey(selected),
                          value: selected,
                          isExpanded: true,
                          decoration: InputDecoration(
                            labelText: widget.practice
                                ? 'Class'
                                : 'Next-term class',
                          ),
                          items: [
                            for (int i = 0; i < grades.length; i++)
                              DropdownMenuItem(
                                value: i,
                                child: Text(
                                  '${grades[i].name} · ${pupilCount(grades[i].pupils.length)}',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: (value) => setState(() {
                            selected = value!;
                            search.clear();
                          }),
                        ),
                      ),
                      SizedBox(
                        width: 280,
                        child: TextField(
                          controller: search,
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            prefixIcon: Icon(Icons.search),
                            hintText: 'Find a pupil in this class',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    grade.sections.length == 1
                        ? 'This class has one active section.'
                        : 'Drag a pupil to another section or choose a destination under Move to.',
                  ),
                  const SizedBox(height: 14),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final columns = (constraints.maxWidth / 360)
                          .floor()
                          .clamp(1, 3);
                      final width =
                          (constraints.maxWidth - (columns - 1) * 14) / columns;
                      return Wrap(
                        spacing: 14,
                        runSpacing: 14,
                        children: [
                          for (final section in grade.sections)
                            SizedBox(
                              width: width,
                              child: sectionPanel(grade, section),
                            ),
                        ],
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
        ),
        Material(
          color: Colors.white,
          elevation: 3,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Wrap(
                spacing: 16,
                runSpacing: 10,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${positions.length} placements · $changes changed',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      if (widget.practice)
                        const Text(
                          'Practice only · Student records stay unchanged',
                        ),
                      if (draftWarning != null)
                        Text(
                          draftWarning!,
                          style: const TextStyle(color: Colors.brown),
                        )
                      else if (dirty)
                        const Text('Unsaved changes')
                      else if (version > 0)
                        const Text(
                          'Draft saved',
                          style: TextStyle(color: AppColors.green),
                        ),
                      if (graduates > 0) Text('$graduates graduating'),
                      if (missing > 0)
                        Text(
                          widget.setupOnly ? 'Fees pending for $missing receiving sections' : feesDeferred
                              ? 'Fee setup deferred for $missing sections'
                              : 'Publish fees for $missing receiving sections to continue',
                          style: const TextStyle(color: Colors.brown),
                        ),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: saving ? null : save,
                        icon: const Icon(Icons.save_outlined),
                        label: Text(saving ? 'Saving…' : 'Save draft'),
                      ),
                      OutlinedButton(
                        onPressed: history.isEmpty ? null : undo,
                        child: const Text('Undo last move'),
                      ),
                      if (widget.setupOnly)
                        FilledButton(
                          onPressed: saving ? null : () => save(returnToSetup: true),
                          child: const Text('Save and return'),
                        )
                      else FilledButton(
                        onPressed: saving || (missing > 0 && !feesDeferred)
                            ? null
                            : () => review(grades),
                        child: const Text('Review all classes'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget sectionPanel(_Grade grade, _Section section) {
    final query = search.text.trim().toLowerCase();
    final pupils = grade.pupils.where(
      (p) =>
          positions[p.id] == section.id &&
          (p.name.toLowerCase().contains(query) ||
              p.id.toLowerCase().contains(query)),
    );
    final total = count(section);
    final capacity = section.capacity;
    return DragTarget<_Pupil>(
      onWillAcceptWithDetails: (d) =>
          grade.pupils.contains(d.data) &&
          positions[d.data.id] != section.id &&
          !full(section),
      onAcceptWithDetails: (d) => move(d.data, section),
      builder: (context, candidates, rejected) => Container(
        decoration: BoxDecoration(
          color: candidates.isNotEmpty ? AppColors.greenSoft : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: candidates.isEmpty ? AppColors.border : AppColors.green,
          ),
        ),
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    section.name,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  capacity == null ? '$total' : '$total / $capacity',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ],
            ),
            Text(spaces(section)),
            if (!widget.practice && !section.feesReady)
              const Text('Fees pending', style: TextStyle(color: Colors.brown)),
            if (capacity != null && capacity > 0)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: LinearProgressIndicator(value: total / capacity),
              ),
            if (pupils.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Text(
                  total == 0 ? 'No pupils assigned' : 'No matching pupils',
                ),
              ),
            for (final pupil in pupils) pupilRow(grade, section, pupil),
          ],
        ),
      ),
    );
  }

  Widget pupilRow(_Grade grade, _Section section, _Pupil pupil) {
    final targets = grade.sections.where((s) => s.id != section.id);
    final changed = pupil.initial != section.id;
    final row = Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        color: changed ? AppColors.greenSoft : null,
        border: const Border(top: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          if (targets.isNotEmpty)
            const Icon(Icons.drag_indicator, color: AppColors.muted, size: 18),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  pupil.name,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(
                  '${pupil.id} · ${pupil.currentClass}',
                  style: const TextStyle(fontSize: 12, color: AppColors.muted),
                ),
                if (changed)
                  Text(
                    'From ${grade.sections.firstWhere((s) => s.id == pupil.initial).name}',
                    style: const TextStyle(fontSize: 12),
                  ),
              ],
            ),
          ),
          if (targets.isNotEmpty)
            PopupMenuButton<_Section>(
              tooltip: 'Move ${pupil.name}',
              onSelected: (target) => move(pupil, target),
              itemBuilder: (_) => [
                for (final target in targets)
                  PopupMenuItem(
                    value: target,
                    enabled: !full(target),
                    child: Text('${target.name} · ${spaces(target)}'),
                  ),
              ],
              child: const Padding(
                padding: EdgeInsets.all(8),
                child: Row(
                  children: [Text('Move to'), Icon(Icons.arrow_drop_down)],
                ),
              ),
            ),
        ],
      ),
    );
    if (targets.isEmpty) return row;
    return Draggable<_Pupil>(
      data: pupil,
      feedback: Material(
        elevation: 4,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Text(pupil.name),
        ),
      ),
      childWhenDragging: Opacity(opacity: .4, child: row),
      child: row,
    );
  }

  Future<void> review(List<_Grade> grades) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          widget.practice ? 'Practice placements' : 'Begin ${widget.termName}?',
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final grade in grades)
                for (final section in grade.sections)
                  if (count(section) > 0)
                    ListTile(
                      title: Text(section.name),
                      trailing: Text(pupilCount(count(section))),
                    ),
              if (graduates > 0) Text('$graduates graduating'),
              Text(
                widget.practice
                    ? 'These moves are for practice only. No student records or fees will change.'
                    : 'Apply ${positions.length} placements and assign the fees for each receiving section.',
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Back to classes'),
          ),
          if (!widget.practice)
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text('Begin ${widget.termName}'),
            ),
        ],
      ),
    );
    if (mounted && !widget.practice && confirmed == true) {
      Navigator.pop(context, (sections: Map.of(positions), version: version));
    }
  }
}
