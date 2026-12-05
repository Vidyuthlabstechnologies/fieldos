// Which tabs the project screen shows to each site role, and that the tab
// numbers everything else uses (deep links, search, the tour) still land on
// the right tab for a role that sees them all.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase/supabase.dart';

import 'package:fieldos_mobile/auth/auth_service.dart';
import 'package:fieldos_mobile/auth/site_roles.dart';
import 'package:fieldos_mobile/core/theme.dart';
import 'package:fieldos_mobile/data/app_database.dart';
import 'package:fieldos_mobile/features/project/project_detail_screen.dart';
import 'package:fieldos_mobile/features/team/site_team_screen.dart';
import 'package:fieldos_mobile/l10n/language.dart';
import 'package:fieldos_mobile/providers.dart';
import 'package:fieldos_mobile/sync/cloud_sync_providers.dart';

SiteAccessFor _as(String role) => SiteAccessFor(
      companyRole: role == SiteRole.viewer ? Roles.viewer : (role == SiteRole.owner ? Roles.owner : Roles.member),
      member: role == SiteRole.owner
          ? null
          : ProjectMember(
              id: 'm', projectId: 'p', userId: 'u', role: role, createdAt: DateTime(2026), updatedAt: DateTime(2026)),
    );

void main() {
  test('who sees which tabs', () {
    List<int> t(String r) => projectTabsFor(_as(r));
    expect(projectTabsFor(null), [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]);
    for (final r in [SiteRole.owner, SiteRole.projectManager, SiteRole.siteEngineer, SiteRole.accounts]) {
      expect(t(r), hasLength(projectTabCount), reason: r);
    }
    // Money (6) is only for the roles that see all tabs.
    for (final r in [SiteRole.storekeeper, SiteRole.security, SiteRole.qualityOfficer, SiteRole.viewer]) {
      expect(t(r), isNot(contains(6)), reason: r);
      expect(t(r), isNot(contains(11)), reason: r);
    }
    expect(t(SiteRole.security), [2, 3, 10]);
    expect(t(SiteRole.qualityOfficer), contains(8));
    expect(t(SiteRole.storekeeper), contains(4));
  });

  Future<void> open(WidgetTester tester, String role, {int initialTab = 0}) async {
    setCurrentLanguage(AppLanguage.en);
    final db = AppDatabase.memory();
    addTearDown(db.close);
    final container = ProviderContainer(overrides: [
      appDatabaseProvider.overrideWithValue(db),
      cloudSyncClientProvider.overrideWith((ref) {
        final c = SupabaseClient('http://localhost:1', 'anon',
            authOptions: const AuthClientOptions(autoRefreshToken: false, authFlowType: AuthFlowType.implicit));
        ref.onDispose(c.dispose);
        return c;
      }),
      mySiteAccessProvider.overrideWith((ref, id) async => _as(role)),
    ]);
    addTearDown(container.dispose);
    late Project project;
    await tester.runAsync(() async {
      project = await db.projectDao.create(ProjectsCompanion.insert(id: 'p', companyId: 'c', name: 'Tower B'));
    });
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: buildFieldOsTheme(Brightness.light),
        home: ProjectDetailScreen(project: project, initialTab: initialTab),
      ),
    ));
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  testWidgets('security sees Issues, Chat and Workers, not Money or Procure', (tester) async {
    await open(tester, SiteRole.security);
    expect(find.widgetWithText(Tab, 'Issues'), findsOneWidget);
    expect(find.widgetWithText(Tab, 'Chat'), findsOneWidget);
    expect(find.widgetWithText(Tab, 'Workers'), findsOneWidget);
    expect(find.widgetWithText(Tab, 'Money'), findsNothing);
    expect(find.widgetWithText(Tab, 'Procure'), findsNothing);
    expect(find.widgetWithText(Tab, 'Labour'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a role that sees only some tabs opens on its first when the asked-for tab is hidden', (tester) async {
    await open(tester, SiteRole.qualityOfficer, initialTab: 6); // Money
    expect(find.widgetWithText(Tab, 'Money'), findsNothing);
    expect(find.widgetWithText(Tab, 'Inspections'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a site manager still sees all twelve tabs', (tester) async {
    await open(tester, SiteRole.projectManager);
    for (final l in ['Tasks', 'DPR', 'Issues', 'Chat', 'Procure', 'Labour', 'Money', 'Equipment', 'Inspections', 'Documents', 'Workers', 'Estimation']) {
      expect(find.widgetWithText(Tab, l), findsOneWidget, reason: l);
    }
  });

  testWidgets('a deep link to a tab the role still sees lands on it', (tester) async {
    await open(tester, SiteRole.viewer, initialTab: 8); // Inspections
    final bar = tester.widget<TabBar>(find.byType(TabBar));
    expect(bar.controller!.index, projectTabsFor(_as(SiteRole.viewer)).indexOf(8));
    expect(tester.takeException(), isNull);
  });
}
