/// Providers for the search feature.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../data/models/ao3_work.dart';
import '../../data/models/search_filters.dart';
import '../../data/repositories/search_repository.dart';

final searchRepositoryProvider = Provider<SearchRepository>((ref) {
  return SearchRepository(ref.watch(apiClientProvider), ref.watch(cacheStoreProvider));
});

final class PresetsNotifier extends AsyncNotifier<List<Preset>> {
  @override
  Future<List<Preset>> build() {
    return ref.watch(searchRepositoryProvider).listPresets();
  }

  Future<void> reload() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(
      () => ref.read(searchRepositoryProvider).listPresets(),
    );
  }

  Future<Preset> create(
    String name,
    SearchFilters filters, {
    String source = 'ao3',
  }) async {
    final preset = await ref
        .read(searchRepositoryProvider)
        .createPreset(name, filters, source: source);
    final current = [...(state.value ?? <Preset>[]), preset]
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    state = AsyncData(current);
    return preset;
  }

  Future<void> delete(int presetId) async {
    await ref.read(searchRepositoryProvider).deletePreset(presetId);
    final next = (state.value ?? <Preset>[])
        .where((preset) => preset.id != presetId)
        .toList(growable: false);
    state = AsyncData(next);
  }
}

final presetsProvider = AsyncNotifierProvider<PresetsNotifier, List<Preset>>(
  PresetsNotifier.new,
);
