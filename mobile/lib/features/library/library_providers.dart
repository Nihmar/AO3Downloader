/// Providers for the library feature.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../data/cache/file_cache.dart';
import '../../data/services/library_file_exporter.dart';
import '../../data/repositories/library_repository.dart';

final class LibraryRefreshNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void bump() {
    // The reader bumps after its last save, which may outlive the container.
    if (ref.mounted) state = state + 1;
  }
}

final libraryRefreshTickProvider = NotifierProvider<LibraryRefreshNotifier, int>(
  LibraryRefreshNotifier.new,
);

final libraryRepositoryProvider = Provider<LibraryRepository>((ref) {
  return LibraryRepository(ref.watch(apiClientProvider), ref.watch(cacheStoreProvider));
});

final fileCacheProvider = Provider<FileCache>((ref) {
  return FileCache(
    client: ref.watch(apiClientProvider),
    cache: ref.watch(cacheStoreProvider),
  );
});
final fileExporterProvider = Provider<LibraryFileExporter>((ref) {
  return LibraryFileExporter(
    client: ref.watch(apiClientProvider),
    fileCache: ref.watch(fileCacheProvider),
    storage: ref.watch(deviceStorageProvider),
  );
});
