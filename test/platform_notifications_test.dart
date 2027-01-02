import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:school_management_app/src/platform/domain/platform_models.dart';
import 'package:school_management_app/src/platform/presentation/platform_admin_shell.dart';
import 'package:school_management_app/src/theme/app_theme.dart';

import 'support/fake_platform_repository.dart';

class _Queue extends FakePlatformRepository {
  final queryCategories = <String>[];

  // The live assignment summary lacks progress fields. Its numeric fallback
  // must not hide an assigned school whose registration is in progress.
  @override
  Future<ManagedSchoolPage> getSchools({
    String? searchTerm,
    String? region,
    String? district,
    String? status,
    String? accountManagerId,
    int page = 0,
    int size = 10,
  }) async {
    final data = await super.getSchools(page: page, size: size);
    return ManagedSchoolPage(
      schools: [
        for (final school in data.schools) school.copyWith(progress: 0),
      ],
      totalElements: data.totalElements,
      totalPages: data.totalPages,
      currentPage: data.currentPage,
      pageSize: data.pageSize,
    );
  }

  @override
  Future<NeedsAttentionPage> getNeedsAttentionItems({
    required String category,
    String? searchTerm,
    int page = 0,
    int size = 20,
  }) async {
    queryCategories.add(category);
    return NeedsAttentionPage(
      items: const [
        NeedsAttentionItem(
          id: 'school-WR-022-07-approval',
          category: 'SCHOOL_APPROVALS',
          priority: 'HIGH',
          title: 'Covenant Gate School',
          description: 'Private contact details',
          entityType: 'SCHOOL',
          entityId: 'WR-022-07',
          status: 'PENDING_APPROVAL',
          actionTarget: 'SCHOOL_REVIEW',
        ),
      ],
      totalElements: 1,
      totalPages: 1,
      currentPage: page,
      pageSize: size,
    );
  }
}

void main() {
  for (final role in PlatformRole.values) {
    testWidgets('${role.label} bell opens the correct scoped task', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1450, 960));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final api = _Queue();
      String? path;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: PlatformAdminShell(
            role: role,
            userDisplayName: 'Esi',
            accessToken: 'preview',
            repository: api,
            dashboardFuture: api.getAccountManagerDashboard(),
            cachedDashboard: null,
            onRefreshAccessToken: () async => null,
            onRefreshDashboard: () {},
            initialPage: PlatformPage.overview,
            createSchool: false,
            resumeOnboarding: false,
            schoolCode: null,
            basePath: '/manager',
            onNavigatePath: (value) => path = value,
            onOpenSchoolAdministrator: ([school]) {},
            onLogout: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Notifications'));
      await tester.pumpAndSettle();
      expect(find.text('Needs action'), findsOneWidget);
      expect(find.text('Mark all read'), findsNothing);
      expect(find.text('Private contact details'), findsNothing);
      if (role == PlatformRole.accountManager) {
        expect(api.queryCategories, isEmpty);
        expect(find.text('Review school'), findsNothing);
        await tester.tap(find.text('Aseda Preparatory School').hitTestable());
        await tester.pumpAndSettle();
        expect(path, '/manager/onboarding/ER-018-09');
      } else {
        expect(api.queryCategories, contains('ALL'));
        await tester.tap(find.text('Review school'));
        await tester.pumpAndSettle();
        expect(path, '/manager/schools/WR-022-07');
      }
    });
  }
}
