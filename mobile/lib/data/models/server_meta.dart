/// Metadata returned by `GET /api/meta`, used to bootstrap filters and settings.
library;

final class IdNameOption {
  const IdNameOption({required this.id, required this.name});

  factory IdNameOption.fromJson(Object? json) {
    final map = json is Map<String, dynamic> ? json : const <String, dynamic>{};
    return IdNameOption(
      id: '${map['id'] ?? ''}',
      name: '${map['name'] ?? ''}',
    );
  }

  final String id;
  final String name;
}

final class ValueLabelOption {
  const ValueLabelOption({required this.value, required this.label});

  factory ValueLabelOption.fromJson(Object? json) {
    final map = json is Map<String, dynamic> ? json : const <String, dynamic>{};
    return ValueLabelOption(
      value: '${map['value'] ?? ''}',
      label: '${map['label'] ?? ''}',
    );
  }

  final String value;
  final String label;
}

final class LanguageOption {
  const LanguageOption({required this.code, required this.name});

  factory LanguageOption.fromJson(Object? json) {
    final map = json is Map<String, dynamic> ? json : const <String, dynamic>{};
    return LanguageOption(
      code: '${map['code'] ?? ''}',
      name: '${map['name'] ?? ''}',
    );
  }

  final String code;
  final String name;
}

final class SourceMeta {
  const SourceMeta({
    required this.id,
    required this.name,
    required this.enabled,
    required this.formats,
    required this.capabilities,
    required this.minInterval,
    required this.timeout,
    required this.retries,
    required this.concurrency,
    required this.jobWorkers,
    required this.bulkLimit,
    required this.bulkMax,
    required this.bulkCollectMax,
    required this.filterOptions,
  });

  factory SourceMeta.fromJson(Object? raw) {
    final map = raw is Map ? raw.map((key, value) => MapEntry('$key', value)) : const <String, dynamic>{};
    final capsRaw = map['capabilities'];
    final caps = capsRaw is Map
        ? capsRaw.map((key, value) => MapEntry('$key', value))
        : const <String, dynamic>{};
    final optionsRaw = map['filter_options'];
    return SourceMeta(
      id: '${map['id'] ?? 'ao3'}',
      name: '${map['name'] ?? map['id'] ?? 'Archive of Our Own'}',
      enabled: map['enabled'] != false,
      formats: _stringList(map['formats']),
      capabilities: caps,
      minInterval: _asDouble(map['min_interval']),
      timeout: _asDouble(map['timeout']),
      retries: _asInt(map['retries']),
      concurrency: _asInt(map['concurrency']),
      jobWorkers: _asInt(map['job_workers']),
      bulkLimit: _asInt(map['bulk_limit']),
      bulkMax: _asInt(map['bulk_max']),
      bulkCollectMax: _asInt(map['bulk_collect_max']),
      filterOptions: optionsRaw is Map
          ? optionsRaw.map((key, value) => MapEntry('$key', value))
          : const <String, dynamic>{},
    );
  }

  final String id;
  final String name;
  final bool enabled;
  final List<String> formats;
  final Map<String, dynamic> capabilities;
  final double minInterval;
  final double timeout;
  final int retries;
  final int concurrency;
  final int jobWorkers;
  final int bulkLimit;
  final int bulkMax;
  final int bulkCollectMax;
  final Map<String, dynamic> filterOptions;

  bool capability(String key) => capabilities[key] == true;
  bool get supportsSearch => capability('search');
  bool get supportsBulk => capability('bulk');
  bool get supportsAutocomplete => capability('autocomplete');
  bool get supportsAuth => capability('auth');
  bool get isFfn => id == 'ffn';
  bool get isAo3 => id == 'ao3';
}

final class ServerMeta {
  const ServerMeta({
    required this.raw,
    required this.version,
    required this.host,
    required this.port,
    required this.dataDir,
    required this.downloadsDir,
    required this.bulkLimit,
    required this.bulkMax,
    required this.bulkCollectMax,
    required this.concurrency,
    required this.jobWorkers,
    required this.minInterval,
    required this.timeout,
    required this.retries,
    required this.userAgent,
    required this.defaultFormats,
    required this.formats,
    required this.ratings,
    required this.warnings,
    required this.categories,
    required this.languages,
    required this.sortColumns,
    required this.sortDirections,
    this.sources = const <SourceMeta>[],
    this.fromCache = false,
  });

  factory ServerMeta.fromJson(Map<String, dynamic> json, {bool fromCache = false}) {
    final raw = Map<String, dynamic>.unmodifiable(json);
    List<T> listOf<T>(String key, T Function(Object?) parse) {
      final value = raw[key];
      if (value is! List) return <T>[];
      return value.map(parse).toList(growable: false);
    }

    return ServerMeta(
      raw: raw,
      version: '${raw['version'] ?? ''}',
      host: '${raw['host'] ?? ''}',
      port: _asInt(raw['port']),
      dataDir: '${raw['data_dir'] ?? ''}',
      downloadsDir: '${raw['downloads_dir'] ?? ''}',
      bulkLimit: _asInt(raw['bulk_limit']),
      bulkMax: _asInt(raw['bulk_max']),
      bulkCollectMax: _asInt(raw['bulk_collect_max']),
      concurrency: _asInt(raw['concurrency']),
      jobWorkers: _asInt(raw['job_workers']),
      minInterval: _asDouble(raw['min_interval']),
      timeout: _asDouble(raw['timeout']),
      retries: _asInt(raw['retries']),
      userAgent: '${raw['user_agent'] ?? ''}',
      defaultFormats: _stringList(raw['default_formats']),
      formats: _stringList(raw['formats']),
      ratings: listOf('ratings', IdNameOption.fromJson),
      warnings: listOf('warnings', IdNameOption.fromJson),
      categories: listOf('categories', IdNameOption.fromJson),
      languages: listOf('languages', LanguageOption.fromJson),
      sortColumns: listOf('sort_columns', ValueLabelOption.fromJson),
      sortDirections: listOf('sort_directions', ValueLabelOption.fromJson),
      sources: listOf('sources', SourceMeta.fromJson),
      fromCache: fromCache,
    );
  }

  final Map<String, dynamic> raw;
  final String version;
  final String host;
  final int port;
  final String dataDir;
  final String downloadsDir;
  final int bulkLimit;
  final int bulkMax;
  final int bulkCollectMax;
  final int concurrency;
  final int jobWorkers;
  final double minInterval;
  final double timeout;
  final int retries;
  final String userAgent;
  final List<String> defaultFormats;
  final List<String> formats;
  final List<IdNameOption> ratings;
  final List<IdNameOption> warnings;
  final List<IdNameOption> categories;
  final List<LanguageOption> languages;
  final List<ValueLabelOption> sortColumns;
  final List<ValueLabelOption> sortDirections;
  final List<SourceMeta> sources;
  final bool fromCache;

  SourceMeta? sourceById(String id) {
    final normalized = id.trim().toLowerCase();
    for (final source in sources) {
      if (source.id.toLowerCase() == normalized) return source;
    }
    if (normalized == 'ao3') {
      // Backward compatibility with servers that only exposed AO3 fields.
      return SourceMeta(
        id: 'ao3',
        name: 'Archive of Our Own',
        enabled: true,
        formats: formats.isNotEmpty ? formats : const ['html', 'epub', 'pdf', 'mobi', 'azw3'],
        capabilities: const {
          'search': true,
          'bulk': true,
          'autocomplete': true,
          'auth': true,
        },
        minInterval: minInterval,
        timeout: timeout,
        retries: retries,
        concurrency: concurrency,
        jobWorkers: jobWorkers,
        bulkLimit: bulkLimit,
        bulkMax: bulkMax,
        bulkCollectMax: bulkCollectMax,
        filterOptions: raw,
      );
    }
    return null;
  }

  List<SourceMeta> get availableSources {
    if (sources.isNotEmpty) return sources;
    final fallback = sourceById('ao3');
    return fallback == null ? const <SourceMeta>[] : [fallback];
  }

  List<SourceMeta> get enabledSources {
    final enabled = availableSources.where((source) => source.enabled).toList(growable: false);
    return enabled.isEmpty ? availableSources : enabled;
  }

  bool get ffnEnabled => sourceById('ffn')?.enabled == true;
  bool get wattpadEnabled => sourceById('wattpad')?.enabled == true;

  String sourceName(String id) =>
      sourceById(id)?.name ??
      (id == 'ffn'
          ? 'FanFiction.Net'
          : id == 'wattpad' ? 'Wattpad' : 'Archive of Our Own');

  ServerMeta asCached() => ServerMeta(
    raw: raw,
    version: version,
    host: host,
    port: port,
    dataDir: dataDir,
    downloadsDir: downloadsDir,
    bulkLimit: bulkLimit,
    bulkMax: bulkMax,
    bulkCollectMax: bulkCollectMax,
    concurrency: concurrency,
    jobWorkers: jobWorkers,
    minInterval: minInterval,
    timeout: timeout,
    retries: retries,
    userAgent: userAgent,
    defaultFormats: defaultFormats,
    formats: formats,
    ratings: ratings,
    warnings: warnings,
    categories: categories,
    languages: languages,
    sortColumns: sortColumns,
    sortDirections: sortDirections,
    sources: sources,
    fromCache: true,
  );
}

int _asInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse('${value ?? ''}') ?? 0;
}

double _asDouble(Object? value) {
  if (value is num) return value.toDouble();
  return double.tryParse('${value ?? ''}') ?? 0;
}

List<String> _stringList(Object? value) {
  if (value is! List) return const <String>[];
  return value.map((item) => '$item').toList(growable: false);
}
