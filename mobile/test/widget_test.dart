import 'package:ao3downloader_mobile/app/app.dart';
import 'package:ao3downloader_mobile/app/providers.dart';
import 'package:ao3downloader_mobile/core/preferences/app_preferences.dart';
import 'package:ao3downloader_mobile/data/cache/app_database.dart';
import 'package:ao3downloader_mobile/data/models/server_meta.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

ServerMeta sampleMeta() => ServerMeta.fromJson(const {
  'version': '0.1.0',
  'host': '0.0.0.0',
  'port': 8000,
  'formats': ['html', 'epub'],
  'default_formats': ['html'],
  'bulk_limit': 50,
  'bulk_max': 200,
  'job_workers': 2,
  'concurrency': 2,
  'min_interval': 5,
  'timeout': 30,
  'retries': 2,
  'user_agent': 'TestAgent',
  'ratings': [],
  'warnings': [],
  'categories': [],
  'languages': [],
  'sort_columns': [],
  'sort_directions': [],
});

Future<Widget> buildTestApp({
  Map<String, Object> prefs = const {},
  Future<ServerMeta> Function(String baseUrl)? probe,
}) async {
  SharedPreferences.setMockInitialValues(prefs);
  final shared = await SharedPreferences.getInstance();
  final db = AppDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  return ProviderScope(
    overrides: [
      preferencesProvider.overrideWithValue(AppPreferences(shared)),
      databaseProvider.overrideWithValue(db),
      if (probe != null) serverProbeProvider.overrideWithValue(probe),
      if (probe != null) metaProvider.overrideWith((ref) async => sampleMeta()),
    ],
    child: const Ao3DownloaderApp(),
  );
}

void main() {
  testWidgets('shows setup screen when no server is configured', (tester) async {
    final app = await buildTestApp();
    await tester.pumpWidget(app);
    await tester.pumpAndSettle();

    expect(find.text('AO3 Downloader'), findsOneWidget);
    expect(find.text('Server address'), findsOneWidget);
    expect(find.text('Connect'), findsOneWidget);
  });

  testWidgets('setup validates empty address', (tester) async {
    final app = await buildTestApp();
    await tester.pumpWidget(app);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Connect'));
    await tester.pump();
    expect(find.text('Enter the server address.'), findsOneWidget);
  });

  testWidgets('setup connects and opens the tabbed shell', (tester) async {
    final app = await buildTestApp(probe: (url) async => sampleMeta());
    await tester.pumpWidget(app);
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '100.64.0.2:8000');
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();

    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.text('Search AO3'), findsOneWidget);
    expect(find.text('Queue'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);
  });

  testWidgets('starts in the shell when a server is saved', (tester) async {
    final app = await buildTestApp(
      prefs: {'server_url': 'http://100.64.0.2:8000'},
      probe: (url) async => sampleMeta(),
    );
    await tester.pumpWidget(app);
    await tester.pumpAndSettle();

    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.text('Search AO3'), findsOneWidget);
  });
}
