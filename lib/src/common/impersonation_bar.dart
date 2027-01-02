import 'dart:async';

import 'package:flutter/material.dart';

/// Keeps school-only UI restrictions local to the delegated navigator.
class SchoolAdminImpersonationScope extends InheritedWidget {
  const SchoolAdminImpersonationScope({super.key, required super.child});

  static bool active(BuildContext context) =>
      context.getInheritedWidgetOfExactType<SchoolAdminImpersonationScope>() !=
      null;

  @override
  bool updateShouldNotify(SchoolAdminImpersonationScope oldWidget) => false;
}

class ImpersonationBar extends StatelessWidget {
  const ImpersonationBar({
    super.key,
    required this.name,
    required this.initiator,
    required this.expiresAt,
    required this.onEnd,
    this.school,
    this.activityLogged = false,
  });

  final String name, initiator;
  final String? school;
  final bool activityLogged;
  final DateTime expiresAt;
  final VoidCallback? onEnd;

  static const indigo = Color(0xFF30296B);
  static const gold = Color(0xFFFFD475);

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 700;
    return Material(
      color: indigo,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 12 : 24,
            vertical: 10,
          ),
          child: Row(
            children: [
              if (!compact) ...[
                const Icon(
                  Icons.admin_panel_settings_outlined,
                  color: gold,
                  size: 28,
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      school == null
                          ? 'Viewing as $name'
                          : 'Impersonating $name',
                      maxLines: compact ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    DefaultTextStyle(
                      style: const TextStyle(
                        color: Color(0xFFE4E2FF),
                        fontSize: 13,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      child: Wrap(
                        spacing: 16,
                        runSpacing: 2,
                        children: [
                          if (school != null) Text(school!),
                          Text(
                            school == null
                                ? 'Parent portal · Read-only'
                                : 'School admin · Read-only',
                            style: const TextStyle(
                              color: gold,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text('Initiated by $initiator'),
                          if (activityLogged) const Text('Activity logged'),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Flex(
                direction: compact ? Axis.vertical : Axis.horizontal,
                children: [
                  StreamBuilder<int>(
                    stream: Stream.periodic(
                      const Duration(seconds: 1),
                      (i) => i,
                    ),
                    builder: (context, _) {
                      final seconds =
                          (expiresAt.difference(DateTime.now()).inMilliseconds /
                                  1000)
                              .ceil()
                              .clamp(0, 3600);
                      final minutes = (seconds ~/ 60).toString().padLeft(
                        2,
                        '0',
                      );
                      final remainder = (seconds % 60).toString().padLeft(
                        2,
                        '0',
                      );
                      return Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.timer_outlined,
                            color: gold,
                            size: 17,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            '$minutes:$remainder',
                            semanticsLabel:
                                '$minutes minutes and $remainder seconds remaining',
                            style: const TextStyle(
                              color: gold,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                  SizedBox(width: compact ? 0 : 20, height: compact ? 4 : 0),
                  FilledButton(
                    onPressed: onEnd,
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: indigo,
                      padding: EdgeInsets.symmetric(
                        horizontal: compact ? 12 : 20,
                      ),
                      minimumSize: Size(0, compact ? 36 : 40),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(9),
                      ),
                    ),
                    child: const Text('End session'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
