import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/app.dart';
import 'app/providers.dart';
import 'core/preferences/app_preferences.dart';
import 'data/cache/app_database.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  final supportDir = await getApplicationSupportDirectory();
  final dbFile = File(p.join(supportDir.path, 'ao3downloader_cache.sqlite'));
  final database = AppDatabase(NativeDatabase(dbFile));
  runApp(
    ProviderScope(
      overrides: [
        preferencesProvider.overrideWithValue(AppPreferences(prefs)),
        databaseProvider.overrideWithValue(database),
      ],
      child: const Ao3DownloaderApp(),
    ),
  );
}
