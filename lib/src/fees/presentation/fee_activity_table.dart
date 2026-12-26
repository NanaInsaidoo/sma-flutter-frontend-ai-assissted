import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

class FeeTableColumn {
  const FeeTableColumn(this.label, this.width, {this.numeric = false});

  final String label;
  final double width;
  final bool numeric;
}

class FeeActivityTable extends StatelessWidget {
  const FeeActivityTable({
    super.key,
    required this.columns,
    required this.rows,
    required this.scrollController,
    required this.sortColumn,
    required this.ascending,
    required this.onSort,
    this.actionWidth = 124,
    this.rowHeight,
  });

  final List<FeeTableColumn> columns;
  final List<DataRow> rows;
  final ScrollController scrollController;
  final int? sortColumn;
  final bool ascending;
  final void Function(int, bool) onSort;
  final double actionWidth;
  final double? rowHeight;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final dataWidth = columns.fold(
        0.0,
        (total, column) => total + column.width,
      );
      final needsScroll = constraints.maxWidth < dataWidth + actionWidth;
      final tableWidth = needsScroll
          ? dataWidth + actionWidth
          : constraints.maxWidth;
      final extraWidth =
          (tableWidth - actionWidth - dataWidth) / columns.length;
      final table = DataTable(
        showCheckboxColumn: false,
        horizontalMargin: 16,
        columnSpacing: 16,
        dataRowMinHeight: rowHeight ?? 64,
        dataRowMaxHeight: rowHeight ?? 76,
        headingRowColor: const WidgetStatePropertyAll(AppColors.background),
        headingTextStyle: const TextStyle(
          color: AppColors.navy,
          fontSize: 12,
          fontWeight: FontWeight.w800,
        ),
        sortColumnIndex: sortColumn,
        sortAscending: ascending,
        columns: [
          for (final (index, column) in columns.indexed)
            DataColumn(
              label: Flexible(
                child: Text(column.label, overflow: TextOverflow.ellipsis),
              ),
              tooltip: 'Sort by ${column.label.toLowerCase()}',
              columnWidth: FixedColumnWidth(column.width + extraWidth),
              numeric: column.numeric,
              onSort: (_, ascending) => onSort(index, ascending),
            ),
          DataColumn(
            label: const Text('Action'),
            columnWidth: FixedColumnWidth(actionWidth),
          ),
        ],
        rows: rows,
      );
      if (!needsScroll) return table;
      return Scrollbar(
        controller: scrollController,
        thumbVisibility: true,
        child: SingleChildScrollView(
          controller: scrollController,
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.only(bottom: 10),
          child: SizedBox(width: tableWidth, child: table),
        ),
      );
    },
  );
}

class FeeTableText extends StatelessWidget {
  const FeeTableText(this.value, {super.key, this.style, this.maxLines = 1});

  final String value;
  final TextStyle? style;
  final int maxLines;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: value,
    excludeFromSemantics: true,
    child: Text(
      value,
      style: style,
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
    ),
  );
}
