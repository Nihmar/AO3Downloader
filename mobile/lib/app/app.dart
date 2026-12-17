/// Root widget: server setup gate + tabbed router.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/setup/setup_screen.dart';
import 'providers.dart';
import 'router.dart';
import 'theme.dart';

final class Ao3DownloaderApp extends ConsumerWidget {
  const Ao3DownloaderApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final serverUrl = ref.watch(serverUrlProvider);
    final themeMode = ref.watch(themeModeProvider);
    final light = buildLightTheme();
    final dark = buildDarkTheme();

    if (serverUrl == null) {
      return MaterialApp(
        title: 'AO3 Downloader',
        debugShowCheckedModeBanner: false,
        theme: light,
        darkTheme: dark,
        themeMode: themeMode,
        home: const SetupScreen(),
      );
    }

    return MaterialApp.router(
      title: 'AO3 Downloader',
      debugShowCheckedModeBanner: false,
      theme: light,
      darkTheme: dark,
      themeMode: themeMode,
      routerConfig: ref.watch(routerProvider),
    );
  }
}
