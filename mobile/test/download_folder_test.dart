import 'package:ao3downloader_mobile/app/providers.dart';
import 'package:ao3downloader_mobile/core/device_storage.dart';
import 'package:ao3downloader_mobile/core/preferences/app_preferences.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

final class _FakeStorage implements UserFolderStorage {
  DownloadFolder? nextFolder;
  final List<String> released = [];

  @override
  Future<DownloadFolder?> pickFolder() async => nextFolder;

  @override
  Future<SavedFolderFile> saveFile({
    required String treeUri,
    required String sourcePath,
    required String fileName,
    required String mimeType,
  }) async {
    return SavedFolderFile(uri: '$treeUri/$fileName', name: fileName);
  }

  @override
  Future<void> releaseFolder(String treeUri) async {
    released.add(treeUri);
  }
}

void main() {
  test('persists the chosen folder and releases old folder permissions', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = AppPreferences(await SharedPreferences.getInstance());
    final storage = _FakeStorage();
    final container = ProviderContainer(
      overrides: [
        preferencesProvider.overrideWithValue(prefs),
        deviceStorageProvider.overrideWithValue(storage),
      ],
    );
    addTearDown(container.dispose);

    expect(container.read(downloadFolderProvider), isNull);
    storage.nextFolder = const DownloadFolder(uri: 'content://tree/one', name: 'One');
    final first = await container.read(downloadFolderProvider.notifier).pickFolder();
    expect(first?.name, 'One');
    expect(container.read(downloadFolderProvider)?.uri, 'content://tree/one');
    expect(prefs.downloadFolder?.name, 'One');

    storage.nextFolder = const DownloadFolder(uri: 'content://tree/two', name: 'Two');
    await container.read(downloadFolderProvider.notifier).pickFolder();
    expect(storage.released, ['content://tree/one']);
    expect(prefs.downloadFolder?.uri, 'content://tree/two');

    await container.read(downloadFolderProvider.notifier).clear();
    expect(storage.released, ['content://tree/one', 'content://tree/two']);
    expect(container.read(downloadFolderProvider), isNull);
    expect(prefs.downloadFolder, isNull);
  });
}
