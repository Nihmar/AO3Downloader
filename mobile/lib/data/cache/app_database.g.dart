// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_database.dart';

// ignore_for_file: type=lint
class $CachedResponsesTable extends CachedResponses
    with TableInfo<$CachedResponsesTable, CachedResponse> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $CachedResponsesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _cacheKeyMeta = const VerificationMeta(
    'cacheKey',
  );
  @override
  late final GeneratedColumn<String> cacheKey = GeneratedColumn<String>(
    'cache_key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _bodyJsonMeta = const VerificationMeta(
    'bodyJson',
  );
  @override
  late final GeneratedColumn<String> bodyJson = GeneratedColumn<String>(
    'body_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _fetchedAtMeta = const VerificationMeta(
    'fetchedAt',
  );
  @override
  late final GeneratedColumn<DateTime> fetchedAt = GeneratedColumn<DateTime>(
    'fetched_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [cacheKey, bodyJson, fetchedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'cached_responses';
  @override
  VerificationContext validateIntegrity(
    Insertable<CachedResponse> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('cache_key')) {
      context.handle(
        _cacheKeyMeta,
        cacheKey.isAcceptableOrUnknown(data['cache_key']!, _cacheKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_cacheKeyMeta);
    }
    if (data.containsKey('body_json')) {
      context.handle(
        _bodyJsonMeta,
        bodyJson.isAcceptableOrUnknown(data['body_json']!, _bodyJsonMeta),
      );
    } else if (isInserting) {
      context.missing(_bodyJsonMeta);
    }
    if (data.containsKey('fetched_at')) {
      context.handle(
        _fetchedAtMeta,
        fetchedAt.isAcceptableOrUnknown(data['fetched_at']!, _fetchedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_fetchedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {cacheKey};
  @override
  CachedResponse map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return CachedResponse(
      cacheKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}cache_key'],
      )!,
      bodyJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}body_json'],
      )!,
      fetchedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}fetched_at'],
      )!,
    );
  }

  @override
  $CachedResponsesTable createAlias(String alias) {
    return $CachedResponsesTable(attachedDatabase, alias);
  }
}

class CachedResponse extends DataClass implements Insertable<CachedResponse> {
  final String cacheKey;
  final String bodyJson;
  final DateTime fetchedAt;
  const CachedResponse({
    required this.cacheKey,
    required this.bodyJson,
    required this.fetchedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['cache_key'] = Variable<String>(cacheKey);
    map['body_json'] = Variable<String>(bodyJson);
    map['fetched_at'] = Variable<DateTime>(fetchedAt);
    return map;
  }

  CachedResponsesCompanion toCompanion(bool nullToAbsent) {
    return CachedResponsesCompanion(
      cacheKey: Value(cacheKey),
      bodyJson: Value(bodyJson),
      fetchedAt: Value(fetchedAt),
    );
  }

  factory CachedResponse.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return CachedResponse(
      cacheKey: serializer.fromJson<String>(json['cacheKey']),
      bodyJson: serializer.fromJson<String>(json['bodyJson']),
      fetchedAt: serializer.fromJson<DateTime>(json['fetchedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'cacheKey': serializer.toJson<String>(cacheKey),
      'bodyJson': serializer.toJson<String>(bodyJson),
      'fetchedAt': serializer.toJson<DateTime>(fetchedAt),
    };
  }

  CachedResponse copyWith({
    String? cacheKey,
    String? bodyJson,
    DateTime? fetchedAt,
  }) => CachedResponse(
    cacheKey: cacheKey ?? this.cacheKey,
    bodyJson: bodyJson ?? this.bodyJson,
    fetchedAt: fetchedAt ?? this.fetchedAt,
  );
  CachedResponse copyWithCompanion(CachedResponsesCompanion data) {
    return CachedResponse(
      cacheKey: data.cacheKey.present ? data.cacheKey.value : this.cacheKey,
      bodyJson: data.bodyJson.present ? data.bodyJson.value : this.bodyJson,
      fetchedAt: data.fetchedAt.present ? data.fetchedAt.value : this.fetchedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('CachedResponse(')
          ..write('cacheKey: $cacheKey, ')
          ..write('bodyJson: $bodyJson, ')
          ..write('fetchedAt: $fetchedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(cacheKey, bodyJson, fetchedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CachedResponse &&
          other.cacheKey == this.cacheKey &&
          other.bodyJson == this.bodyJson &&
          other.fetchedAt == this.fetchedAt);
}

class CachedResponsesCompanion extends UpdateCompanion<CachedResponse> {
  final Value<String> cacheKey;
  final Value<String> bodyJson;
  final Value<DateTime> fetchedAt;
  final Value<int> rowid;
  const CachedResponsesCompanion({
    this.cacheKey = const Value.absent(),
    this.bodyJson = const Value.absent(),
    this.fetchedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  CachedResponsesCompanion.insert({
    required String cacheKey,
    required String bodyJson,
    required DateTime fetchedAt,
    this.rowid = const Value.absent(),
  }) : cacheKey = Value(cacheKey),
       bodyJson = Value(bodyJson),
       fetchedAt = Value(fetchedAt);
  static Insertable<CachedResponse> custom({
    Expression<String>? cacheKey,
    Expression<String>? bodyJson,
    Expression<DateTime>? fetchedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (cacheKey != null) 'cache_key': cacheKey,
      if (bodyJson != null) 'body_json': bodyJson,
      if (fetchedAt != null) 'fetched_at': fetchedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  CachedResponsesCompanion copyWith({
    Value<String>? cacheKey,
    Value<String>? bodyJson,
    Value<DateTime>? fetchedAt,
    Value<int>? rowid,
  }) {
    return CachedResponsesCompanion(
      cacheKey: cacheKey ?? this.cacheKey,
      bodyJson: bodyJson ?? this.bodyJson,
      fetchedAt: fetchedAt ?? this.fetchedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (cacheKey.present) {
      map['cache_key'] = Variable<String>(cacheKey.value);
    }
    if (bodyJson.present) {
      map['body_json'] = Variable<String>(bodyJson.value);
    }
    if (fetchedAt.present) {
      map['fetched_at'] = Variable<DateTime>(fetchedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('CachedResponsesCompanion(')
          ..write('cacheKey: $cacheKey, ')
          ..write('bodyJson: $bodyJson, ')
          ..write('fetchedAt: $fetchedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $LibraryWorksCacheTable extends LibraryWorksCache
    with TableInfo<$LibraryWorksCacheTable, LibraryWorksCacheData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LibraryWorksCacheTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _serverUrlMeta = const VerificationMeta(
    'serverUrl',
  );
  @override
  late final GeneratedColumn<String> serverUrl = GeneratedColumn<String>(
    'server_url',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sourceMeta = const VerificationMeta('source');
  @override
  late final GeneratedColumn<String> source = GeneratedColumn<String>(
    'source',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('ao3'),
  );
  static const VerificationMeta _workIdMeta = const VerificationMeta('workId');
  @override
  late final GeneratedColumn<int> workId = GeneratedColumn<int>(
    'work_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _payloadJsonMeta = const VerificationMeta(
    'payloadJson',
  );
  @override
  late final GeneratedColumn<String> payloadJson = GeneratedColumn<String>(
    'payload_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    serverUrl,
    source,
    workId,
    payloadJson,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'library_works_cache';
  @override
  VerificationContext validateIntegrity(
    Insertable<LibraryWorksCacheData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('server_url')) {
      context.handle(
        _serverUrlMeta,
        serverUrl.isAcceptableOrUnknown(data['server_url']!, _serverUrlMeta),
      );
    } else if (isInserting) {
      context.missing(_serverUrlMeta);
    }
    if (data.containsKey('source')) {
      context.handle(
        _sourceMeta,
        source.isAcceptableOrUnknown(data['source']!, _sourceMeta),
      );
    }
    if (data.containsKey('work_id')) {
      context.handle(
        _workIdMeta,
        workId.isAcceptableOrUnknown(data['work_id']!, _workIdMeta),
      );
    } else if (isInserting) {
      context.missing(_workIdMeta);
    }
    if (data.containsKey('payload_json')) {
      context.handle(
        _payloadJsonMeta,
        payloadJson.isAcceptableOrUnknown(
          data['payload_json']!,
          _payloadJsonMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_payloadJsonMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {serverUrl, source, workId};
  @override
  LibraryWorksCacheData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return LibraryWorksCacheData(
      serverUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}server_url'],
      )!,
      source: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source'],
      )!,
      workId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}work_id'],
      )!,
      payloadJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload_json'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $LibraryWorksCacheTable createAlias(String alias) {
    return $LibraryWorksCacheTable(attachedDatabase, alias);
  }
}

class LibraryWorksCacheData extends DataClass
    implements Insertable<LibraryWorksCacheData> {
  final String serverUrl;
  final String source;
  final int workId;
  final String payloadJson;
  final DateTime updatedAt;
  const LibraryWorksCacheData({
    required this.serverUrl,
    required this.source,
    required this.workId,
    required this.payloadJson,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['server_url'] = Variable<String>(serverUrl);
    map['source'] = Variable<String>(source);
    map['work_id'] = Variable<int>(workId);
    map['payload_json'] = Variable<String>(payloadJson);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    return map;
  }

  LibraryWorksCacheCompanion toCompanion(bool nullToAbsent) {
    return LibraryWorksCacheCompanion(
      serverUrl: Value(serverUrl),
      source: Value(source),
      workId: Value(workId),
      payloadJson: Value(payloadJson),
      updatedAt: Value(updatedAt),
    );
  }

  factory LibraryWorksCacheData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return LibraryWorksCacheData(
      serverUrl: serializer.fromJson<String>(json['serverUrl']),
      source: serializer.fromJson<String>(json['source']),
      workId: serializer.fromJson<int>(json['workId']),
      payloadJson: serializer.fromJson<String>(json['payloadJson']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'serverUrl': serializer.toJson<String>(serverUrl),
      'source': serializer.toJson<String>(source),
      'workId': serializer.toJson<int>(workId),
      'payloadJson': serializer.toJson<String>(payloadJson),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
    };
  }

  LibraryWorksCacheData copyWith({
    String? serverUrl,
    String? source,
    int? workId,
    String? payloadJson,
    DateTime? updatedAt,
  }) => LibraryWorksCacheData(
    serverUrl: serverUrl ?? this.serverUrl,
    source: source ?? this.source,
    workId: workId ?? this.workId,
    payloadJson: payloadJson ?? this.payloadJson,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  LibraryWorksCacheData copyWithCompanion(LibraryWorksCacheCompanion data) {
    return LibraryWorksCacheData(
      serverUrl: data.serverUrl.present ? data.serverUrl.value : this.serverUrl,
      source: data.source.present ? data.source.value : this.source,
      workId: data.workId.present ? data.workId.value : this.workId,
      payloadJson: data.payloadJson.present
          ? data.payloadJson.value
          : this.payloadJson,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LibraryWorksCacheData(')
          ..write('serverUrl: $serverUrl, ')
          ..write('source: $source, ')
          ..write('workId: $workId, ')
          ..write('payloadJson: $payloadJson, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(serverUrl, source, workId, payloadJson, updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LibraryWorksCacheData &&
          other.serverUrl == this.serverUrl &&
          other.source == this.source &&
          other.workId == this.workId &&
          other.payloadJson == this.payloadJson &&
          other.updatedAt == this.updatedAt);
}

class LibraryWorksCacheCompanion
    extends UpdateCompanion<LibraryWorksCacheData> {
  final Value<String> serverUrl;
  final Value<String> source;
  final Value<int> workId;
  final Value<String> payloadJson;
  final Value<DateTime> updatedAt;
  final Value<int> rowid;
  const LibraryWorksCacheCompanion({
    this.serverUrl = const Value.absent(),
    this.source = const Value.absent(),
    this.workId = const Value.absent(),
    this.payloadJson = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  LibraryWorksCacheCompanion.insert({
    required String serverUrl,
    this.source = const Value.absent(),
    required int workId,
    required String payloadJson,
    required DateTime updatedAt,
    this.rowid = const Value.absent(),
  }) : serverUrl = Value(serverUrl),
       workId = Value(workId),
       payloadJson = Value(payloadJson),
       updatedAt = Value(updatedAt);
  static Insertable<LibraryWorksCacheData> custom({
    Expression<String>? serverUrl,
    Expression<String>? source,
    Expression<int>? workId,
    Expression<String>? payloadJson,
    Expression<DateTime>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (serverUrl != null) 'server_url': serverUrl,
      if (source != null) 'source': source,
      if (workId != null) 'work_id': workId,
      if (payloadJson != null) 'payload_json': payloadJson,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  LibraryWorksCacheCompanion copyWith({
    Value<String>? serverUrl,
    Value<String>? source,
    Value<int>? workId,
    Value<String>? payloadJson,
    Value<DateTime>? updatedAt,
    Value<int>? rowid,
  }) {
    return LibraryWorksCacheCompanion(
      serverUrl: serverUrl ?? this.serverUrl,
      source: source ?? this.source,
      workId: workId ?? this.workId,
      payloadJson: payloadJson ?? this.payloadJson,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (serverUrl.present) {
      map['server_url'] = Variable<String>(serverUrl.value);
    }
    if (source.present) {
      map['source'] = Variable<String>(source.value);
    }
    if (workId.present) {
      map['work_id'] = Variable<int>(workId.value);
    }
    if (payloadJson.present) {
      map['payload_json'] = Variable<String>(payloadJson.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LibraryWorksCacheCompanion(')
          ..write('serverUrl: $serverUrl, ')
          ..write('source: $source, ')
          ..write('workId: $workId, ')
          ..write('payloadJson: $payloadJson, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $PendingProgressTable extends PendingProgress
    with TableInfo<$PendingProgressTable, PendingProgressData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PendingProgressTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _serverUrlMeta = const VerificationMeta(
    'serverUrl',
  );
  @override
  late final GeneratedColumn<String> serverUrl = GeneratedColumn<String>(
    'server_url',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sourceMeta = const VerificationMeta('source');
  @override
  late final GeneratedColumn<String> source = GeneratedColumn<String>(
    'source',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('ao3'),
  );
  static const VerificationMeta _workIdMeta = const VerificationMeta('workId');
  @override
  late final GeneratedColumn<int> workId = GeneratedColumn<int>(
    'work_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _chapterIndexMeta = const VerificationMeta(
    'chapterIndex',
  );
  @override
  late final GeneratedColumn<int> chapterIndex = GeneratedColumn<int>(
    'chapter_index',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _scrollPercentMeta = const VerificationMeta(
    'scrollPercent',
  );
  @override
  late final GeneratedColumn<double> scrollPercent = GeneratedColumn<double>(
    'scroll_percent',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _chapterTitleMeta = const VerificationMeta(
    'chapterTitle',
  );
  @override
  late final GeneratedColumn<String> chapterTitle = GeneratedColumn<String>(
    'chapter_title',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    serverUrl,
    source,
    workId,
    chapterIndex,
    scrollPercent,
    chapterTitle,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'pending_progress';
  @override
  VerificationContext validateIntegrity(
    Insertable<PendingProgressData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('server_url')) {
      context.handle(
        _serverUrlMeta,
        serverUrl.isAcceptableOrUnknown(data['server_url']!, _serverUrlMeta),
      );
    } else if (isInserting) {
      context.missing(_serverUrlMeta);
    }
    if (data.containsKey('source')) {
      context.handle(
        _sourceMeta,
        source.isAcceptableOrUnknown(data['source']!, _sourceMeta),
      );
    }
    if (data.containsKey('work_id')) {
      context.handle(
        _workIdMeta,
        workId.isAcceptableOrUnknown(data['work_id']!, _workIdMeta),
      );
    } else if (isInserting) {
      context.missing(_workIdMeta);
    }
    if (data.containsKey('chapter_index')) {
      context.handle(
        _chapterIndexMeta,
        chapterIndex.isAcceptableOrUnknown(
          data['chapter_index']!,
          _chapterIndexMeta,
        ),
      );
    }
    if (data.containsKey('scroll_percent')) {
      context.handle(
        _scrollPercentMeta,
        scrollPercent.isAcceptableOrUnknown(
          data['scroll_percent']!,
          _scrollPercentMeta,
        ),
      );
    }
    if (data.containsKey('chapter_title')) {
      context.handle(
        _chapterTitleMeta,
        chapterTitle.isAcceptableOrUnknown(
          data['chapter_title']!,
          _chapterTitleMeta,
        ),
      );
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {serverUrl, source, workId};
  @override
  PendingProgressData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PendingProgressData(
      serverUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}server_url'],
      )!,
      source: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source'],
      )!,
      workId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}work_id'],
      )!,
      chapterIndex: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}chapter_index'],
      )!,
      scrollPercent: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}scroll_percent'],
      )!,
      chapterTitle: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}chapter_title'],
      ),
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $PendingProgressTable createAlias(String alias) {
    return $PendingProgressTable(attachedDatabase, alias);
  }
}

class PendingProgressData extends DataClass
    implements Insertable<PendingProgressData> {
  final String serverUrl;
  final String source;
  final int workId;
  final int chapterIndex;
  final double scrollPercent;
  final String? chapterTitle;
  final DateTime updatedAt;
  const PendingProgressData({
    required this.serverUrl,
    required this.source,
    required this.workId,
    required this.chapterIndex,
    required this.scrollPercent,
    this.chapterTitle,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['server_url'] = Variable<String>(serverUrl);
    map['source'] = Variable<String>(source);
    map['work_id'] = Variable<int>(workId);
    map['chapter_index'] = Variable<int>(chapterIndex);
    map['scroll_percent'] = Variable<double>(scrollPercent);
    if (!nullToAbsent || chapterTitle != null) {
      map['chapter_title'] = Variable<String>(chapterTitle);
    }
    map['updated_at'] = Variable<DateTime>(updatedAt);
    return map;
  }

  PendingProgressCompanion toCompanion(bool nullToAbsent) {
    return PendingProgressCompanion(
      serverUrl: Value(serverUrl),
      source: Value(source),
      workId: Value(workId),
      chapterIndex: Value(chapterIndex),
      scrollPercent: Value(scrollPercent),
      chapterTitle: chapterTitle == null && nullToAbsent
          ? const Value.absent()
          : Value(chapterTitle),
      updatedAt: Value(updatedAt),
    );
  }

  factory PendingProgressData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PendingProgressData(
      serverUrl: serializer.fromJson<String>(json['serverUrl']),
      source: serializer.fromJson<String>(json['source']),
      workId: serializer.fromJson<int>(json['workId']),
      chapterIndex: serializer.fromJson<int>(json['chapterIndex']),
      scrollPercent: serializer.fromJson<double>(json['scrollPercent']),
      chapterTitle: serializer.fromJson<String?>(json['chapterTitle']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'serverUrl': serializer.toJson<String>(serverUrl),
      'source': serializer.toJson<String>(source),
      'workId': serializer.toJson<int>(workId),
      'chapterIndex': serializer.toJson<int>(chapterIndex),
      'scrollPercent': serializer.toJson<double>(scrollPercent),
      'chapterTitle': serializer.toJson<String?>(chapterTitle),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
    };
  }

  PendingProgressData copyWith({
    String? serverUrl,
    String? source,
    int? workId,
    int? chapterIndex,
    double? scrollPercent,
    Value<String?> chapterTitle = const Value.absent(),
    DateTime? updatedAt,
  }) => PendingProgressData(
    serverUrl: serverUrl ?? this.serverUrl,
    source: source ?? this.source,
    workId: workId ?? this.workId,
    chapterIndex: chapterIndex ?? this.chapterIndex,
    scrollPercent: scrollPercent ?? this.scrollPercent,
    chapterTitle: chapterTitle.present ? chapterTitle.value : this.chapterTitle,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  PendingProgressData copyWithCompanion(PendingProgressCompanion data) {
    return PendingProgressData(
      serverUrl: data.serverUrl.present ? data.serverUrl.value : this.serverUrl,
      source: data.source.present ? data.source.value : this.source,
      workId: data.workId.present ? data.workId.value : this.workId,
      chapterIndex: data.chapterIndex.present
          ? data.chapterIndex.value
          : this.chapterIndex,
      scrollPercent: data.scrollPercent.present
          ? data.scrollPercent.value
          : this.scrollPercent,
      chapterTitle: data.chapterTitle.present
          ? data.chapterTitle.value
          : this.chapterTitle,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PendingProgressData(')
          ..write('serverUrl: $serverUrl, ')
          ..write('source: $source, ')
          ..write('workId: $workId, ')
          ..write('chapterIndex: $chapterIndex, ')
          ..write('scrollPercent: $scrollPercent, ')
          ..write('chapterTitle: $chapterTitle, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    serverUrl,
    source,
    workId,
    chapterIndex,
    scrollPercent,
    chapterTitle,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PendingProgressData &&
          other.serverUrl == this.serverUrl &&
          other.source == this.source &&
          other.workId == this.workId &&
          other.chapterIndex == this.chapterIndex &&
          other.scrollPercent == this.scrollPercent &&
          other.chapterTitle == this.chapterTitle &&
          other.updatedAt == this.updatedAt);
}

class PendingProgressCompanion extends UpdateCompanion<PendingProgressData> {
  final Value<String> serverUrl;
  final Value<String> source;
  final Value<int> workId;
  final Value<int> chapterIndex;
  final Value<double> scrollPercent;
  final Value<String?> chapterTitle;
  final Value<DateTime> updatedAt;
  final Value<int> rowid;
  const PendingProgressCompanion({
    this.serverUrl = const Value.absent(),
    this.source = const Value.absent(),
    this.workId = const Value.absent(),
    this.chapterIndex = const Value.absent(),
    this.scrollPercent = const Value.absent(),
    this.chapterTitle = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PendingProgressCompanion.insert({
    required String serverUrl,
    this.source = const Value.absent(),
    required int workId,
    this.chapterIndex = const Value.absent(),
    this.scrollPercent = const Value.absent(),
    this.chapterTitle = const Value.absent(),
    required DateTime updatedAt,
    this.rowid = const Value.absent(),
  }) : serverUrl = Value(serverUrl),
       workId = Value(workId),
       updatedAt = Value(updatedAt);
  static Insertable<PendingProgressData> custom({
    Expression<String>? serverUrl,
    Expression<String>? source,
    Expression<int>? workId,
    Expression<int>? chapterIndex,
    Expression<double>? scrollPercent,
    Expression<String>? chapterTitle,
    Expression<DateTime>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (serverUrl != null) 'server_url': serverUrl,
      if (source != null) 'source': source,
      if (workId != null) 'work_id': workId,
      if (chapterIndex != null) 'chapter_index': chapterIndex,
      if (scrollPercent != null) 'scroll_percent': scrollPercent,
      if (chapterTitle != null) 'chapter_title': chapterTitle,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PendingProgressCompanion copyWith({
    Value<String>? serverUrl,
    Value<String>? source,
    Value<int>? workId,
    Value<int>? chapterIndex,
    Value<double>? scrollPercent,
    Value<String?>? chapterTitle,
    Value<DateTime>? updatedAt,
    Value<int>? rowid,
  }) {
    return PendingProgressCompanion(
      serverUrl: serverUrl ?? this.serverUrl,
      source: source ?? this.source,
      workId: workId ?? this.workId,
      chapterIndex: chapterIndex ?? this.chapterIndex,
      scrollPercent: scrollPercent ?? this.scrollPercent,
      chapterTitle: chapterTitle ?? this.chapterTitle,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (serverUrl.present) {
      map['server_url'] = Variable<String>(serverUrl.value);
    }
    if (source.present) {
      map['source'] = Variable<String>(source.value);
    }
    if (workId.present) {
      map['work_id'] = Variable<int>(workId.value);
    }
    if (chapterIndex.present) {
      map['chapter_index'] = Variable<int>(chapterIndex.value);
    }
    if (scrollPercent.present) {
      map['scroll_percent'] = Variable<double>(scrollPercent.value);
    }
    if (chapterTitle.present) {
      map['chapter_title'] = Variable<String>(chapterTitle.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PendingProgressCompanion(')
          ..write('serverUrl: $serverUrl, ')
          ..write('source: $source, ')
          ..write('workId: $workId, ')
          ..write('chapterIndex: $chapterIndex, ')
          ..write('scrollPercent: $scrollPercent, ')
          ..write('chapterTitle: $chapterTitle, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $OfflineFilesTable extends OfflineFiles
    with TableInfo<$OfflineFilesTable, OfflineFile> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $OfflineFilesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _serverUrlMeta = const VerificationMeta(
    'serverUrl',
  );
  @override
  late final GeneratedColumn<String> serverUrl = GeneratedColumn<String>(
    'server_url',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sourceMeta = const VerificationMeta('source');
  @override
  late final GeneratedColumn<String> source = GeneratedColumn<String>(
    'source',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('ao3'),
  );
  static const VerificationMeta _workIdMeta = const VerificationMeta('workId');
  @override
  late final GeneratedColumn<int> workId = GeneratedColumn<int>(
    'work_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _formatMeta = const VerificationMeta('format');
  @override
  late final GeneratedColumn<String> format = GeneratedColumn<String>(
    'format',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _localPathMeta = const VerificationMeta(
    'localPath',
  );
  @override
  late final GeneratedColumn<String> localPath = GeneratedColumn<String>(
    'local_path',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sizeMeta = const VerificationMeta('size');
  @override
  late final GeneratedColumn<int> size = GeneratedColumn<int>(
    'size',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _versionMeta = const VerificationMeta(
    'version',
  );
  @override
  late final GeneratedColumn<String> version = GeneratedColumn<String>(
    'version',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _downloadedAtMeta = const VerificationMeta(
    'downloadedAt',
  );
  @override
  late final GeneratedColumn<DateTime> downloadedAt = GeneratedColumn<DateTime>(
    'downloaded_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    serverUrl,
    source,
    workId,
    format,
    localPath,
    size,
    version,
    downloadedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'offline_files';
  @override
  VerificationContext validateIntegrity(
    Insertable<OfflineFile> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('server_url')) {
      context.handle(
        _serverUrlMeta,
        serverUrl.isAcceptableOrUnknown(data['server_url']!, _serverUrlMeta),
      );
    } else if (isInserting) {
      context.missing(_serverUrlMeta);
    }
    if (data.containsKey('source')) {
      context.handle(
        _sourceMeta,
        source.isAcceptableOrUnknown(data['source']!, _sourceMeta),
      );
    }
    if (data.containsKey('work_id')) {
      context.handle(
        _workIdMeta,
        workId.isAcceptableOrUnknown(data['work_id']!, _workIdMeta),
      );
    } else if (isInserting) {
      context.missing(_workIdMeta);
    }
    if (data.containsKey('format')) {
      context.handle(
        _formatMeta,
        format.isAcceptableOrUnknown(data['format']!, _formatMeta),
      );
    } else if (isInserting) {
      context.missing(_formatMeta);
    }
    if (data.containsKey('local_path')) {
      context.handle(
        _localPathMeta,
        localPath.isAcceptableOrUnknown(data['local_path']!, _localPathMeta),
      );
    } else if (isInserting) {
      context.missing(_localPathMeta);
    }
    if (data.containsKey('size')) {
      context.handle(
        _sizeMeta,
        size.isAcceptableOrUnknown(data['size']!, _sizeMeta),
      );
    } else if (isInserting) {
      context.missing(_sizeMeta);
    }
    if (data.containsKey('version')) {
      context.handle(
        _versionMeta,
        version.isAcceptableOrUnknown(data['version']!, _versionMeta),
      );
    }
    if (data.containsKey('downloaded_at')) {
      context.handle(
        _downloadedAtMeta,
        downloadedAt.isAcceptableOrUnknown(
          data['downloaded_at']!,
          _downloadedAtMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_downloadedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {serverUrl, source, workId, format};
  @override
  OfflineFile map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return OfflineFile(
      serverUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}server_url'],
      )!,
      source: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source'],
      )!,
      workId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}work_id'],
      )!,
      format: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}format'],
      )!,
      localPath: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}local_path'],
      )!,
      size: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}size'],
      )!,
      version: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}version'],
      )!,
      downloadedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}downloaded_at'],
      )!,
    );
  }

  @override
  $OfflineFilesTable createAlias(String alias) {
    return $OfflineFilesTable(attachedDatabase, alias);
  }
}

class OfflineFile extends DataClass implements Insertable<OfflineFile> {
  final String serverUrl;
  final String source;
  final int workId;
  final String format;
  final String localPath;
  final int size;
  final String version;
  final DateTime downloadedAt;
  const OfflineFile({
    required this.serverUrl,
    required this.source,
    required this.workId,
    required this.format,
    required this.localPath,
    required this.size,
    required this.version,
    required this.downloadedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['server_url'] = Variable<String>(serverUrl);
    map['source'] = Variable<String>(source);
    map['work_id'] = Variable<int>(workId);
    map['format'] = Variable<String>(format);
    map['local_path'] = Variable<String>(localPath);
    map['size'] = Variable<int>(size);
    map['version'] = Variable<String>(version);
    map['downloaded_at'] = Variable<DateTime>(downloadedAt);
    return map;
  }

  OfflineFilesCompanion toCompanion(bool nullToAbsent) {
    return OfflineFilesCompanion(
      serverUrl: Value(serverUrl),
      source: Value(source),
      workId: Value(workId),
      format: Value(format),
      localPath: Value(localPath),
      size: Value(size),
      version: Value(version),
      downloadedAt: Value(downloadedAt),
    );
  }

  factory OfflineFile.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return OfflineFile(
      serverUrl: serializer.fromJson<String>(json['serverUrl']),
      source: serializer.fromJson<String>(json['source']),
      workId: serializer.fromJson<int>(json['workId']),
      format: serializer.fromJson<String>(json['format']),
      localPath: serializer.fromJson<String>(json['localPath']),
      size: serializer.fromJson<int>(json['size']),
      version: serializer.fromJson<String>(json['version']),
      downloadedAt: serializer.fromJson<DateTime>(json['downloadedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'serverUrl': serializer.toJson<String>(serverUrl),
      'source': serializer.toJson<String>(source),
      'workId': serializer.toJson<int>(workId),
      'format': serializer.toJson<String>(format),
      'localPath': serializer.toJson<String>(localPath),
      'size': serializer.toJson<int>(size),
      'version': serializer.toJson<String>(version),
      'downloadedAt': serializer.toJson<DateTime>(downloadedAt),
    };
  }

  OfflineFile copyWith({
    String? serverUrl,
    String? source,
    int? workId,
    String? format,
    String? localPath,
    int? size,
    String? version,
    DateTime? downloadedAt,
  }) => OfflineFile(
    serverUrl: serverUrl ?? this.serverUrl,
    source: source ?? this.source,
    workId: workId ?? this.workId,
    format: format ?? this.format,
    localPath: localPath ?? this.localPath,
    size: size ?? this.size,
    version: version ?? this.version,
    downloadedAt: downloadedAt ?? this.downloadedAt,
  );
  OfflineFile copyWithCompanion(OfflineFilesCompanion data) {
    return OfflineFile(
      serverUrl: data.serverUrl.present ? data.serverUrl.value : this.serverUrl,
      source: data.source.present ? data.source.value : this.source,
      workId: data.workId.present ? data.workId.value : this.workId,
      format: data.format.present ? data.format.value : this.format,
      localPath: data.localPath.present ? data.localPath.value : this.localPath,
      size: data.size.present ? data.size.value : this.size,
      version: data.version.present ? data.version.value : this.version,
      downloadedAt: data.downloadedAt.present
          ? data.downloadedAt.value
          : this.downloadedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('OfflineFile(')
          ..write('serverUrl: $serverUrl, ')
          ..write('source: $source, ')
          ..write('workId: $workId, ')
          ..write('format: $format, ')
          ..write('localPath: $localPath, ')
          ..write('size: $size, ')
          ..write('version: $version, ')
          ..write('downloadedAt: $downloadedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    serverUrl,
    source,
    workId,
    format,
    localPath,
    size,
    version,
    downloadedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is OfflineFile &&
          other.serverUrl == this.serverUrl &&
          other.source == this.source &&
          other.workId == this.workId &&
          other.format == this.format &&
          other.localPath == this.localPath &&
          other.size == this.size &&
          other.version == this.version &&
          other.downloadedAt == this.downloadedAt);
}

class OfflineFilesCompanion extends UpdateCompanion<OfflineFile> {
  final Value<String> serverUrl;
  final Value<String> source;
  final Value<int> workId;
  final Value<String> format;
  final Value<String> localPath;
  final Value<int> size;
  final Value<String> version;
  final Value<DateTime> downloadedAt;
  final Value<int> rowid;
  const OfflineFilesCompanion({
    this.serverUrl = const Value.absent(),
    this.source = const Value.absent(),
    this.workId = const Value.absent(),
    this.format = const Value.absent(),
    this.localPath = const Value.absent(),
    this.size = const Value.absent(),
    this.version = const Value.absent(),
    this.downloadedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  OfflineFilesCompanion.insert({
    required String serverUrl,
    this.source = const Value.absent(),
    required int workId,
    required String format,
    required String localPath,
    required int size,
    this.version = const Value.absent(),
    required DateTime downloadedAt,
    this.rowid = const Value.absent(),
  }) : serverUrl = Value(serverUrl),
       workId = Value(workId),
       format = Value(format),
       localPath = Value(localPath),
       size = Value(size),
       downloadedAt = Value(downloadedAt);
  static Insertable<OfflineFile> custom({
    Expression<String>? serverUrl,
    Expression<String>? source,
    Expression<int>? workId,
    Expression<String>? format,
    Expression<String>? localPath,
    Expression<int>? size,
    Expression<String>? version,
    Expression<DateTime>? downloadedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (serverUrl != null) 'server_url': serverUrl,
      if (source != null) 'source': source,
      if (workId != null) 'work_id': workId,
      if (format != null) 'format': format,
      if (localPath != null) 'local_path': localPath,
      if (size != null) 'size': size,
      if (version != null) 'version': version,
      if (downloadedAt != null) 'downloaded_at': downloadedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  OfflineFilesCompanion copyWith({
    Value<String>? serverUrl,
    Value<String>? source,
    Value<int>? workId,
    Value<String>? format,
    Value<String>? localPath,
    Value<int>? size,
    Value<String>? version,
    Value<DateTime>? downloadedAt,
    Value<int>? rowid,
  }) {
    return OfflineFilesCompanion(
      serverUrl: serverUrl ?? this.serverUrl,
      source: source ?? this.source,
      workId: workId ?? this.workId,
      format: format ?? this.format,
      localPath: localPath ?? this.localPath,
      size: size ?? this.size,
      version: version ?? this.version,
      downloadedAt: downloadedAt ?? this.downloadedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (serverUrl.present) {
      map['server_url'] = Variable<String>(serverUrl.value);
    }
    if (source.present) {
      map['source'] = Variable<String>(source.value);
    }
    if (workId.present) {
      map['work_id'] = Variable<int>(workId.value);
    }
    if (format.present) {
      map['format'] = Variable<String>(format.value);
    }
    if (localPath.present) {
      map['local_path'] = Variable<String>(localPath.value);
    }
    if (size.present) {
      map['size'] = Variable<int>(size.value);
    }
    if (version.present) {
      map['version'] = Variable<String>(version.value);
    }
    if (downloadedAt.present) {
      map['downloaded_at'] = Variable<DateTime>(downloadedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('OfflineFilesCompanion(')
          ..write('serverUrl: $serverUrl, ')
          ..write('source: $source, ')
          ..write('workId: $workId, ')
          ..write('format: $format, ')
          ..write('localPath: $localPath, ')
          ..write('size: $size, ')
          ..write('version: $version, ')
          ..write('downloadedAt: $downloadedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$AppDatabase extends GeneratedDatabase {
  _$AppDatabase(QueryExecutor e) : super(e);
  $AppDatabaseManager get managers => $AppDatabaseManager(this);
  late final $CachedResponsesTable cachedResponses = $CachedResponsesTable(
    this,
  );
  late final $LibraryWorksCacheTable libraryWorksCache =
      $LibraryWorksCacheTable(this);
  late final $PendingProgressTable pendingProgress = $PendingProgressTable(
    this,
  );
  late final $OfflineFilesTable offlineFiles = $OfflineFilesTable(this);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    cachedResponses,
    libraryWorksCache,
    pendingProgress,
    offlineFiles,
  ];
}

typedef $$CachedResponsesTableCreateCompanionBuilder =
    CachedResponsesCompanion Function({
      required String cacheKey,
      required String bodyJson,
      required DateTime fetchedAt,
      Value<int> rowid,
    });
typedef $$CachedResponsesTableUpdateCompanionBuilder =
    CachedResponsesCompanion Function({
      Value<String> cacheKey,
      Value<String> bodyJson,
      Value<DateTime> fetchedAt,
      Value<int> rowid,
    });

class $$CachedResponsesTableFilterComposer
    extends Composer<_$AppDatabase, $CachedResponsesTable> {
  $$CachedResponsesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get cacheKey => $composableBuilder(
    column: $table.cacheKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get bodyJson => $composableBuilder(
    column: $table.bodyJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get fetchedAt => $composableBuilder(
    column: $table.fetchedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$CachedResponsesTableOrderingComposer
    extends Composer<_$AppDatabase, $CachedResponsesTable> {
  $$CachedResponsesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get cacheKey => $composableBuilder(
    column: $table.cacheKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get bodyJson => $composableBuilder(
    column: $table.bodyJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get fetchedAt => $composableBuilder(
    column: $table.fetchedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$CachedResponsesTableAnnotationComposer
    extends Composer<_$AppDatabase, $CachedResponsesTable> {
  $$CachedResponsesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get cacheKey =>
      $composableBuilder(column: $table.cacheKey, builder: (column) => column);

  GeneratedColumn<String> get bodyJson =>
      $composableBuilder(column: $table.bodyJson, builder: (column) => column);

  GeneratedColumn<DateTime> get fetchedAt =>
      $composableBuilder(column: $table.fetchedAt, builder: (column) => column);
}

class $$CachedResponsesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $CachedResponsesTable,
          CachedResponse,
          $$CachedResponsesTableFilterComposer,
          $$CachedResponsesTableOrderingComposer,
          $$CachedResponsesTableAnnotationComposer,
          $$CachedResponsesTableCreateCompanionBuilder,
          $$CachedResponsesTableUpdateCompanionBuilder,
          (
            CachedResponse,
            BaseReferences<
              _$AppDatabase,
              $CachedResponsesTable,
              CachedResponse
            >,
          ),
          CachedResponse,
          PrefetchHooks Function()
        > {
  $$CachedResponsesTableTableManager(
    _$AppDatabase db,
    $CachedResponsesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$CachedResponsesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$CachedResponsesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$CachedResponsesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> cacheKey = const Value.absent(),
                Value<String> bodyJson = const Value.absent(),
                Value<DateTime> fetchedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => CachedResponsesCompanion(
                cacheKey: cacheKey,
                bodyJson: bodyJson,
                fetchedAt: fetchedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String cacheKey,
                required String bodyJson,
                required DateTime fetchedAt,
                Value<int> rowid = const Value.absent(),
              }) => CachedResponsesCompanion.insert(
                cacheKey: cacheKey,
                bodyJson: bodyJson,
                fetchedAt: fetchedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$CachedResponsesTable, CachedResponse>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $CachedResponsesTable,
                    CachedResponse
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$CachedResponsesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $CachedResponsesTable,
      CachedResponse,
      $$CachedResponsesTableFilterComposer,
      $$CachedResponsesTableOrderingComposer,
      $$CachedResponsesTableAnnotationComposer,
      $$CachedResponsesTableCreateCompanionBuilder,
      $$CachedResponsesTableUpdateCompanionBuilder,
      (
        CachedResponse,
        BaseReferences<_$AppDatabase, $CachedResponsesTable, CachedResponse>,
      ),
      CachedResponse,
      PrefetchHooks Function()
    >;
typedef $$LibraryWorksCacheTableCreateCompanionBuilder =
    LibraryWorksCacheCompanion Function({
      required String serverUrl,
      Value<String> source,
      required int workId,
      required String payloadJson,
      required DateTime updatedAt,
      Value<int> rowid,
    });
typedef $$LibraryWorksCacheTableUpdateCompanionBuilder =
    LibraryWorksCacheCompanion Function({
      Value<String> serverUrl,
      Value<String> source,
      Value<int> workId,
      Value<String> payloadJson,
      Value<DateTime> updatedAt,
      Value<int> rowid,
    });

class $$LibraryWorksCacheTableFilterComposer
    extends Composer<_$AppDatabase, $LibraryWorksCacheTable> {
  $$LibraryWorksCacheTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get serverUrl => $composableBuilder(
    column: $table.serverUrl,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get source => $composableBuilder(
    column: $table.source,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get workId => $composableBuilder(
    column: $table.workId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payloadJson => $composableBuilder(
    column: $table.payloadJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$LibraryWorksCacheTableOrderingComposer
    extends Composer<_$AppDatabase, $LibraryWorksCacheTable> {
  $$LibraryWorksCacheTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get serverUrl => $composableBuilder(
    column: $table.serverUrl,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get source => $composableBuilder(
    column: $table.source,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get workId => $composableBuilder(
    column: $table.workId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payloadJson => $composableBuilder(
    column: $table.payloadJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$LibraryWorksCacheTableAnnotationComposer
    extends Composer<_$AppDatabase, $LibraryWorksCacheTable> {
  $$LibraryWorksCacheTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get serverUrl =>
      $composableBuilder(column: $table.serverUrl, builder: (column) => column);

  GeneratedColumn<String> get source =>
      $composableBuilder(column: $table.source, builder: (column) => column);

  GeneratedColumn<int> get workId =>
      $composableBuilder(column: $table.workId, builder: (column) => column);

  GeneratedColumn<String> get payloadJson => $composableBuilder(
    column: $table.payloadJson,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$LibraryWorksCacheTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $LibraryWorksCacheTable,
          LibraryWorksCacheData,
          $$LibraryWorksCacheTableFilterComposer,
          $$LibraryWorksCacheTableOrderingComposer,
          $$LibraryWorksCacheTableAnnotationComposer,
          $$LibraryWorksCacheTableCreateCompanionBuilder,
          $$LibraryWorksCacheTableUpdateCompanionBuilder,
          (
            LibraryWorksCacheData,
            BaseReferences<
              _$AppDatabase,
              $LibraryWorksCacheTable,
              LibraryWorksCacheData
            >,
          ),
          LibraryWorksCacheData,
          PrefetchHooks Function()
        > {
  $$LibraryWorksCacheTableTableManager(
    _$AppDatabase db,
    $LibraryWorksCacheTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$LibraryWorksCacheTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$LibraryWorksCacheTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$LibraryWorksCacheTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> serverUrl = const Value.absent(),
                Value<String> source = const Value.absent(),
                Value<int> workId = const Value.absent(),
                Value<String> payloadJson = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LibraryWorksCacheCompanion(
                serverUrl: serverUrl,
                source: source,
                workId: workId,
                payloadJson: payloadJson,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String serverUrl,
                Value<String> source = const Value.absent(),
                required int workId,
                required String payloadJson,
                required DateTime updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => LibraryWorksCacheCompanion.insert(
                serverUrl: serverUrl,
                source: source,
                workId: workId,
                payloadJson: payloadJson,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$LibraryWorksCacheTable, LibraryWorksCacheData>(
                    table,
                  ),
                  BaseReferences<
                    _$AppDatabase,
                    $LibraryWorksCacheTable,
                    LibraryWorksCacheData
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$LibraryWorksCacheTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $LibraryWorksCacheTable,
      LibraryWorksCacheData,
      $$LibraryWorksCacheTableFilterComposer,
      $$LibraryWorksCacheTableOrderingComposer,
      $$LibraryWorksCacheTableAnnotationComposer,
      $$LibraryWorksCacheTableCreateCompanionBuilder,
      $$LibraryWorksCacheTableUpdateCompanionBuilder,
      (
        LibraryWorksCacheData,
        BaseReferences<
          _$AppDatabase,
          $LibraryWorksCacheTable,
          LibraryWorksCacheData
        >,
      ),
      LibraryWorksCacheData,
      PrefetchHooks Function()
    >;
typedef $$PendingProgressTableCreateCompanionBuilder =
    PendingProgressCompanion Function({
      required String serverUrl,
      Value<String> source,
      required int workId,
      Value<int> chapterIndex,
      Value<double> scrollPercent,
      Value<String?> chapterTitle,
      required DateTime updatedAt,
      Value<int> rowid,
    });
typedef $$PendingProgressTableUpdateCompanionBuilder =
    PendingProgressCompanion Function({
      Value<String> serverUrl,
      Value<String> source,
      Value<int> workId,
      Value<int> chapterIndex,
      Value<double> scrollPercent,
      Value<String?> chapterTitle,
      Value<DateTime> updatedAt,
      Value<int> rowid,
    });

class $$PendingProgressTableFilterComposer
    extends Composer<_$AppDatabase, $PendingProgressTable> {
  $$PendingProgressTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get serverUrl => $composableBuilder(
    column: $table.serverUrl,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get source => $composableBuilder(
    column: $table.source,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get workId => $composableBuilder(
    column: $table.workId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get chapterIndex => $composableBuilder(
    column: $table.chapterIndex,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get scrollPercent => $composableBuilder(
    column: $table.scrollPercent,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get chapterTitle => $composableBuilder(
    column: $table.chapterTitle,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$PendingProgressTableOrderingComposer
    extends Composer<_$AppDatabase, $PendingProgressTable> {
  $$PendingProgressTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get serverUrl => $composableBuilder(
    column: $table.serverUrl,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get source => $composableBuilder(
    column: $table.source,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get workId => $composableBuilder(
    column: $table.workId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get chapterIndex => $composableBuilder(
    column: $table.chapterIndex,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get scrollPercent => $composableBuilder(
    column: $table.scrollPercent,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get chapterTitle => $composableBuilder(
    column: $table.chapterTitle,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$PendingProgressTableAnnotationComposer
    extends Composer<_$AppDatabase, $PendingProgressTable> {
  $$PendingProgressTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get serverUrl =>
      $composableBuilder(column: $table.serverUrl, builder: (column) => column);

  GeneratedColumn<String> get source =>
      $composableBuilder(column: $table.source, builder: (column) => column);

  GeneratedColumn<int> get workId =>
      $composableBuilder(column: $table.workId, builder: (column) => column);

  GeneratedColumn<int> get chapterIndex => $composableBuilder(
    column: $table.chapterIndex,
    builder: (column) => column,
  );

  GeneratedColumn<double> get scrollPercent => $composableBuilder(
    column: $table.scrollPercent,
    builder: (column) => column,
  );

  GeneratedColumn<String> get chapterTitle => $composableBuilder(
    column: $table.chapterTitle,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$PendingProgressTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $PendingProgressTable,
          PendingProgressData,
          $$PendingProgressTableFilterComposer,
          $$PendingProgressTableOrderingComposer,
          $$PendingProgressTableAnnotationComposer,
          $$PendingProgressTableCreateCompanionBuilder,
          $$PendingProgressTableUpdateCompanionBuilder,
          (
            PendingProgressData,
            BaseReferences<
              _$AppDatabase,
              $PendingProgressTable,
              PendingProgressData
            >,
          ),
          PendingProgressData,
          PrefetchHooks Function()
        > {
  $$PendingProgressTableTableManager(
    _$AppDatabase db,
    $PendingProgressTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PendingProgressTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PendingProgressTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PendingProgressTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> serverUrl = const Value.absent(),
                Value<String> source = const Value.absent(),
                Value<int> workId = const Value.absent(),
                Value<int> chapterIndex = const Value.absent(),
                Value<double> scrollPercent = const Value.absent(),
                Value<String?> chapterTitle = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PendingProgressCompanion(
                serverUrl: serverUrl,
                source: source,
                workId: workId,
                chapterIndex: chapterIndex,
                scrollPercent: scrollPercent,
                chapterTitle: chapterTitle,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String serverUrl,
                Value<String> source = const Value.absent(),
                required int workId,
                Value<int> chapterIndex = const Value.absent(),
                Value<double> scrollPercent = const Value.absent(),
                Value<String?> chapterTitle = const Value.absent(),
                required DateTime updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => PendingProgressCompanion.insert(
                serverUrl: serverUrl,
                source: source,
                workId: workId,
                chapterIndex: chapterIndex,
                scrollPercent: scrollPercent,
                chapterTitle: chapterTitle,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PendingProgressTable, PendingProgressData>(
                    table,
                  ),
                  BaseReferences<
                    _$AppDatabase,
                    $PendingProgressTable,
                    PendingProgressData
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$PendingProgressTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $PendingProgressTable,
      PendingProgressData,
      $$PendingProgressTableFilterComposer,
      $$PendingProgressTableOrderingComposer,
      $$PendingProgressTableAnnotationComposer,
      $$PendingProgressTableCreateCompanionBuilder,
      $$PendingProgressTableUpdateCompanionBuilder,
      (
        PendingProgressData,
        BaseReferences<
          _$AppDatabase,
          $PendingProgressTable,
          PendingProgressData
        >,
      ),
      PendingProgressData,
      PrefetchHooks Function()
    >;
typedef $$OfflineFilesTableCreateCompanionBuilder =
    OfflineFilesCompanion Function({
      required String serverUrl,
      Value<String> source,
      required int workId,
      required String format,
      required String localPath,
      required int size,
      Value<String> version,
      required DateTime downloadedAt,
      Value<int> rowid,
    });
typedef $$OfflineFilesTableUpdateCompanionBuilder =
    OfflineFilesCompanion Function({
      Value<String> serverUrl,
      Value<String> source,
      Value<int> workId,
      Value<String> format,
      Value<String> localPath,
      Value<int> size,
      Value<String> version,
      Value<DateTime> downloadedAt,
      Value<int> rowid,
    });

class $$OfflineFilesTableFilterComposer
    extends Composer<_$AppDatabase, $OfflineFilesTable> {
  $$OfflineFilesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get serverUrl => $composableBuilder(
    column: $table.serverUrl,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get source => $composableBuilder(
    column: $table.source,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get workId => $composableBuilder(
    column: $table.workId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get format => $composableBuilder(
    column: $table.format,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get localPath => $composableBuilder(
    column: $table.localPath,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get size => $composableBuilder(
    column: $table.size,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get downloadedAt => $composableBuilder(
    column: $table.downloadedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$OfflineFilesTableOrderingComposer
    extends Composer<_$AppDatabase, $OfflineFilesTable> {
  $$OfflineFilesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get serverUrl => $composableBuilder(
    column: $table.serverUrl,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get source => $composableBuilder(
    column: $table.source,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get workId => $composableBuilder(
    column: $table.workId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get format => $composableBuilder(
    column: $table.format,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get localPath => $composableBuilder(
    column: $table.localPath,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get size => $composableBuilder(
    column: $table.size,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get downloadedAt => $composableBuilder(
    column: $table.downloadedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$OfflineFilesTableAnnotationComposer
    extends Composer<_$AppDatabase, $OfflineFilesTable> {
  $$OfflineFilesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get serverUrl =>
      $composableBuilder(column: $table.serverUrl, builder: (column) => column);

  GeneratedColumn<String> get source =>
      $composableBuilder(column: $table.source, builder: (column) => column);

  GeneratedColumn<int> get workId =>
      $composableBuilder(column: $table.workId, builder: (column) => column);

  GeneratedColumn<String> get format =>
      $composableBuilder(column: $table.format, builder: (column) => column);

  GeneratedColumn<String> get localPath =>
      $composableBuilder(column: $table.localPath, builder: (column) => column);

  GeneratedColumn<int> get size =>
      $composableBuilder(column: $table.size, builder: (column) => column);

  GeneratedColumn<String> get version =>
      $composableBuilder(column: $table.version, builder: (column) => column);

  GeneratedColumn<DateTime> get downloadedAt => $composableBuilder(
    column: $table.downloadedAt,
    builder: (column) => column,
  );
}

class $$OfflineFilesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $OfflineFilesTable,
          OfflineFile,
          $$OfflineFilesTableFilterComposer,
          $$OfflineFilesTableOrderingComposer,
          $$OfflineFilesTableAnnotationComposer,
          $$OfflineFilesTableCreateCompanionBuilder,
          $$OfflineFilesTableUpdateCompanionBuilder,
          (
            OfflineFile,
            BaseReferences<_$AppDatabase, $OfflineFilesTable, OfflineFile>,
          ),
          OfflineFile,
          PrefetchHooks Function()
        > {
  $$OfflineFilesTableTableManager(_$AppDatabase db, $OfflineFilesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$OfflineFilesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$OfflineFilesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$OfflineFilesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> serverUrl = const Value.absent(),
                Value<String> source = const Value.absent(),
                Value<int> workId = const Value.absent(),
                Value<String> format = const Value.absent(),
                Value<String> localPath = const Value.absent(),
                Value<int> size = const Value.absent(),
                Value<String> version = const Value.absent(),
                Value<DateTime> downloadedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => OfflineFilesCompanion(
                serverUrl: serverUrl,
                source: source,
                workId: workId,
                format: format,
                localPath: localPath,
                size: size,
                version: version,
                downloadedAt: downloadedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String serverUrl,
                Value<String> source = const Value.absent(),
                required int workId,
                required String format,
                required String localPath,
                required int size,
                Value<String> version = const Value.absent(),
                required DateTime downloadedAt,
                Value<int> rowid = const Value.absent(),
              }) => OfflineFilesCompanion.insert(
                serverUrl: serverUrl,
                source: source,
                workId: workId,
                format: format,
                localPath: localPath,
                size: size,
                version: version,
                downloadedAt: downloadedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$OfflineFilesTable, OfflineFile>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $OfflineFilesTable,
                    OfflineFile
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$OfflineFilesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $OfflineFilesTable,
      OfflineFile,
      $$OfflineFilesTableFilterComposer,
      $$OfflineFilesTableOrderingComposer,
      $$OfflineFilesTableAnnotationComposer,
      $$OfflineFilesTableCreateCompanionBuilder,
      $$OfflineFilesTableUpdateCompanionBuilder,
      (
        OfflineFile,
        BaseReferences<_$AppDatabase, $OfflineFilesTable, OfflineFile>,
      ),
      OfflineFile,
      PrefetchHooks Function()
    >;

class $AppDatabaseManager {
  final _$AppDatabase _db;
  $AppDatabaseManager(this._db);
  $$CachedResponsesTableTableManager get cachedResponses =>
      $$CachedResponsesTableTableManager(_db, _db.cachedResponses);
  $$LibraryWorksCacheTableTableManager get libraryWorksCache =>
      $$LibraryWorksCacheTableTableManager(_db, _db.libraryWorksCache);
  $$PendingProgressTableTableManager get pendingProgress =>
      $$PendingProgressTableTableManager(_db, _db.pendingProgress);
  $$OfflineFilesTableTableManager get offlineFiles =>
      $$OfflineFilesTableTableManager(_db, _db.offlineFiles);
}
