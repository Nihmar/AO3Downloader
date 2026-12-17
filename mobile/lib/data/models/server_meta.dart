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
  final bool fromCache;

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
