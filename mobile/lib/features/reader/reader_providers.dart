/// Providers for the reader feature.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../data/repositories/reader_repository.dart';
import '../library/library_providers.dart';

final readerRepositoryProvider = Provider<ReaderRepository>((ref) {
  return ReaderRepository(
    ref.watch(apiClientProvider),
    ref.watch(cacheStoreProvider),
    ref.watch(fileCacheProvider),
  );
});
