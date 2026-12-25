import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ao3downloader_mobile/app/providers.dart';
import 'package:ao3downloader_mobile/core/api_exception.dart';
import 'package:ao3downloader_mobile/core/app_update.dart';
import 'package:ao3downloader_mobile/core/preferences/app_preferences.dart';
import 'package:ao3downloader_mobile/features/update/update_providers.dart';
import 'package:ao3downloader_mobile/features/update/update_widgets.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

final class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);

  final FutureOr<ResponseBody> Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => handler(options);

  @override
  void close({bool force = false}) {}
}

Map<String, Object?> _release(
  String tag, {
  bool draft = false,
  bool prerelease = false,
  String? digest,
}) {
  final version = tag.split('-v').last;
  return {
    'tag_name': tag,
    'draft': draft,
    'prerelease': prerelease,
    'assets': [
      for (final abi in ['arm64-v8a', 'universal'])
        {
          'name': 'ao3downloader-mobile-$version-$abi.apk',
          'browser_download_url': 'https://example.test/$version-$abi.apk',
          'digest': digest ?? 'sha256:${'a' * 64}',
          'size': 10,
        },
    ],
  };
}

AppUpdate _update(List<int> bytes) => AppUpdate(
  version: '0.4.0',
  fileName: 'app.apk',
  url: 'https://example.test/app.apk',
  sha256: sha256.convert(bytes).toString(),
  size: bytes.length,
);

base class _FakeService extends AppUpdateService {
  _FakeService({this.update, this.failure});

  final AppUpdate? update;
  final Object? failure;
  final Completer<File> downloaded = Completer<File>();
  void Function(int, int)? onProgress;
  int checks = 0;
  int installs = 0;

  @override
  Future<String?> currentVersion() async => '0.3.6';

  @override
  Future<AppUpdate?> check(String current) async {
    checks += 1;
    if (failure != null) throw failure!;
    return update;
  }

  @override
  Future<File> download(
    AppUpdate update, {
    void Function(int received, int total)? onProgress,
    CancelToken? cancelToken,
  }) {
    this.onProgress = onProgress;
    unawaited(
      cancelToken!.whenCancel.then((_) {
        if (!downloaded.isCompleted) {
          downloaded.completeError(const RequestCancelledException());
        }
      }),
    );
    return downloaded.future;
  }

  @override
  Future<void> install(File apk) async => installs += 1;

  @override
  Future<void> clearDownloads() async {}
}

Future<ProviderContainer> _pump(
  WidgetTester tester,
  _FakeService service, {
  Map<String, Object> prefs = const {},
}) async {
  SharedPreferences.setMockInitialValues(prefs);
  final shared = await SharedPreferences.getInstance();
  final container = ProviderContainer(
    overrides: [
      preferencesProvider.overrideWithValue(AppPreferences(shared)),
      appUpdateServiceProvider.overrideWithValue(service),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: Column(children: [UpdateBanner(), UpdateSettings()])),
        ),
      ),
    ),
  );
  return container;
}

void main() {
  group('findAppUpdate', () {
    test('ignores server releases and picks the newest app release numerically', () {
      final update = findAppUpdate(
        [
          _release('server-v9.0.0'),
          _release('mobile-v0.3.9'),
          _release('mobile-v0.3.10'),
          _release('mobile-v0.5.0', draft: true),
          _release('mobile-v0.6.0', prerelease: true),
          _release('mobile-v0.7.0', digest: 'missing'),
          'junk',
        ],
        current: '0.3.6',
        arm64: true,
      );
      expect(update?.version, '0.3.10');
      expect(update?.fileName, 'ao3downloader-mobile-0.3.10-arm64-v8a.apk');
    });

    test('offers the universal APK on other processors', () {
      final update = findAppUpdate([_release('mobile-v0.4.0')], current: '0.3.6', arm64: false);
      expect(update?.fileName, endsWith('-universal.apk'));
    });

    test('offers nothing for the same or an older version', () {
      final releases = [_release('mobile-v0.3.6'), _release('mobile-v0.3.5')];
      expect(findAppUpdate(releases, current: '0.3.6', arm64: true), isNull);
      expect(findAppUpdate(releases, current: 'dev', arm64: true), isNull);
    });
  });

  group('download', () {
    late Directory temp;
    final bytes = utf8.encode('apk bytes');
    var requests = 0;

    AppUpdateService service(FutureOr<ResponseBody> Function(RequestOptions) handler) {
      requests = 0;
      final dio = Dio()
        ..httpClientAdapter = _FakeAdapter((options) {
          requests += 1;
          return handler(options);
        });
      return AppUpdateService(dio: dio, directory: () async => temp, arm64: true);
    }

    setUp(() async => temp = await Directory.systemTemp.createTemp('ao3-update-'));
    tearDown(() async {
      if (await temp.exists()) await temp.delete(recursive: true);
    });

    test('keeps a verified APK and reuses it', () async {
      final updates = service((_) => ResponseBody.fromBytes(bytes, 200));
      final file = await updates.download(_update(bytes));
      expect(await file.readAsBytes(), bytes);
      await updates.download(_update(bytes));
      expect(requests, 1);
      await updates.clearDownloads();
      expect(await file.exists(), isFalse);
    });

    test('refuses and deletes an APK whose digest does not match', () async {
      final updates = service((_) => ResponseBody.fromBytes(utf8.encode('tampered'), 200));
      await expectLater(updates.download(_update(bytes)), throwsA(isA<ApiException>()));
      expect(await temp.list().toList(), isEmpty);
    });

    test('reports a failed check as a readable error', () async {
      final updates = service((_) => ResponseBody.fromString('{}', 403));
      await expectLater(updates.check('0.3.6'), throwsA(isA<ApiException>()));
    });
  });

  testWidgets('banner downloads with progress, then opens the installer', (tester) async {
    final service = _FakeService(update: _update([1]));
    final container = await _pump(tester, service);
    await container.read(appUpdateProvider.notifier).checkAutomatically();
    await tester.pump();
    expect(find.text('Version 0.4.0 of the app is available.'), findsOneWidget);

    await tester.tap(find.text('Update'));
    await tester.pump();
    service.onProgress!(42, 100);
    await tester.pump();
    expect(find.text('Downloading update… 42%'), findsNWidgets(2));

    service.downloaded.complete(File('app.apk'));
    await tester.pumpAndSettle();
    expect(service.installs, 1);
  });

  testWidgets('cancel stops the download and keeps the offer', (tester) async {
    final service = _FakeService(update: _update([1]));
    final container = await _pump(tester, service);
    await container.read(appUpdateProvider.notifier).checkAutomatically();
    await tester.pump();
    await tester.tap(find.text('Update'));
    await tester.pump();
    await tester.tap(find.text('Cancel').first);
    await tester.pumpAndSettle();
    expect(service.installs, 0);
    expect(find.text('Version 0.4.0 of the app is available.'), findsOneWidget);
  });

  testWidgets('later hides the banner but Settings still offers the update', (tester) async {
    final container = await _pump(tester, _FakeService(update: _update([1])));
    await container.read(appUpdateProvider.notifier).checkAutomatically();
    await tester.pump();
    await tester.tap(find.text('Later'));
    await tester.pump();
    expect(find.byType(MaterialBanner), findsNothing);
    expect(find.text('Update to 0.4.0'), findsOneWidget);
  });

  testWidgets('automatic checks run once per interval, quietly, and only when enabled', (
    tester,
  ) async {
    final failing = _FakeService(failure: const ApiException('offline'));
    var container = await _pump(tester, failing);
    await container.read(appUpdateProvider.notifier).checkAutomatically();
    await container.read(appUpdateProvider.notifier).checkAutomatically();
    await tester.pump();
    expect(failing.checks, 1);
    expect(find.text('offline'), findsNothing);
    await tester.tap(find.text('Check for updates'));
    await tester.pumpAndSettle();
    expect(find.text('offline'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    final disabled = _FakeService(update: _update([1]));
    container = await _pump(tester, disabled, prefs: {'auto_update_check': false});
    await container.read(appUpdateProvider.notifier).checkAutomatically();
    expect(disabled.checks, 0);
  });
}
