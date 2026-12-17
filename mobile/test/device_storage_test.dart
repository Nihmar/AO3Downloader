import 'package:ao3downloader_mobile/core/device_storage.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('dev.nihmar.ao3downloader/storage');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('pickFolder returns the selected folder from the platform channel', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'pickFolder');
      return {'uri': 'content://tree/primary%3ADownload', 'name': 'Download'};
    });
    final storage = DeviceStorage();
    final folder = await storage.pickFolder();
    expect(folder?.uri, 'content://tree/primary%3ADownload');
    expect(folder?.name, 'Download');
  });

  test('pickFolder returns null when the user cancels', () async {
    messenger.setMockMethodCallHandler(channel, (call) async => null);
    expect(await DeviceStorage().pickFolder(), isNull);
  });

  test('saveFile sends source information and returns the saved document', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'saveFile');
      final args = call.arguments as Map;
      expect(args['treeUri'], 'content://tree/folder');
      expect(args['sourcePath'], '/tmp/work.epub');
      expect(args['fileName'], 'Work (42).epub');
      expect(args['mimeType'], 'application/epub+zip');
      return {'uri': 'content://tree/folder/document/1', 'name': 'Work (42).epub'};
    });
    final saved = await DeviceStorage().saveFile(
      treeUri: 'content://tree/folder',
      sourcePath: '/tmp/work.epub',
      fileName: 'Work (42).epub',
      mimeType: 'application/epub+zip',
    );
    expect(saved.uri, 'content://tree/folder/document/1');
    expect(saved.name, 'Work (42).epub');
  });

  test('platform permission errors are marked as revoked folder access', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(code: 'permission_denied', message: 'Folder access was revoked.');
    });
    await expectLater(
      DeviceStorage().saveFile(
        treeUri: 'content://tree/folder',
        sourcePath: '/tmp/work.epub',
        fileName: 'Work.epub',
        mimeType: 'application/epub+zip',
      ),
      throwsA(
        isA<DeviceStorageException>()
            .having((error) => error.permissionDenied, 'permissionDenied', isTrue)
            .having((error) => error.message, 'message', contains('revoked')),
      ),
    );
  });

  test('releaseFolder swallows platform permission errors', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'releaseFolder');
      throw PlatformException(code: 'permission_denied');
    });
    await DeviceStorage().releaseFolder('content://tree/folder');
  });
}
