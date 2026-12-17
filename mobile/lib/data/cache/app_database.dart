/// Local SQLite cache for the Android client.
///
/// The server remains the source of truth. These tables keep cached responses,
/// library work snapshots, and reading progress that has not yet been synced.
library;

import 'package:drift/drift.dart';

part 'app_database.g.dart';

class CachedResponses extends Table {
  TextColumn get cacheKey => text()();
  TextColumn get bodyJson => text()();
  DateTimeColumn get fetchedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {cacheKey};
}

class LibraryWorksCache extends Table {
  TextColumn get serverUrl => text()();
  IntColumn get workId => integer()();
  TextColumn get payloadJson => text()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {serverUrl, workId};
}

class PendingProgress extends Table {
  TextColumn get serverUrl => text()();
  IntColumn get workId => integer()();
  IntColumn get chapterIndex => integer().withDefault(const Constant(0))();
  RealColumn get scrollPercent => real().withDefault(const Constant(0))();
  TextColumn get chapterTitle => text().nullable()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {serverUrl, workId};
}

class OfflineFiles extends Table {
  TextColumn get serverUrl => text()();
  IntColumn get workId => integer()();
  TextColumn get format => text()();
  TextColumn get localPath => text()();
  IntColumn get size => integer()();
  TextColumn get version => text().withDefault(const Constant(''))();
  DateTimeColumn get downloadedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {serverUrl, workId, format};
}

@DriftDatabase(tables: [CachedResponses, LibraryWorksCache, PendingProgress, OfflineFiles])
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  @override
  int get schemaVersion => 3;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) => m.createAll(),
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.createTable(offlineFiles);
      }
      if (from == 2) {
        await m.addColumn(offlineFiles, offlineFiles.version);
      }
    },
  );
}
