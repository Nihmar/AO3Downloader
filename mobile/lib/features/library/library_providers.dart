/// Providers for the library feature.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../data/cache/file_cache.dart';
import '../../data/repositories/library_repository.dart';

final libraryRepositoryProvider = Provider<LibraryRepository>((ref) {
  return LibraryRepository(ref.watch(apiClientProvider), ref.watch(cacheStoreProvider));
});

final fileCacheProvider = Provider<FileCache>((ref) {
  return FileCache(
    client: ref.watch(apiClientProvider),
    cache: ref.watch(cacheStoreProvider),
  );
});
