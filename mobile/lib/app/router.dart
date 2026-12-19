/// Router with a four-tab navigation shell.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/library/library_screen.dart';
import '../features/queue/queue_screen.dart';
import '../features/reader/reader_screen.dart';
import '../features/search/search_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/shell/app_shell.dart';
import 'providers.dart';

final routerProvider = Provider<GoRouter>((ref) {
  // Rebuild the router if the server changes so navigation restarts cleanly.
  ref.watch(serverUrlProvider);
  return GoRouter(
    initialLocation: '/search',
    routes: [
      GoRoute(
        path: '/read/:workId',
        builder: (context, state) {
          final workId = int.tryParse(state.pathParameters['workId'] ?? '') ?? 0;
          return ReaderScreen(
            workId: workId,
            source: state.uri.queryParameters['source'] ?? 'ao3',
            initialFormat: state.uri.queryParameters['format'] ?? 'html',
          );
        },
      ),
      GoRoute(
        path: '/read/:source/:workId',
        builder: (context, state) {
          final workId = int.tryParse(state.pathParameters['workId'] ?? '') ?? 0;
          return ReaderScreen(
            workId: workId,
            source: state.pathParameters['source'] ?? 'ao3',
            initialFormat: state.uri.queryParameters['format'] ?? 'html',
          );
        },
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return AppShell(navigationShell: navigationShell);
        },
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/search',
                builder: (context, state) => const SearchScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/library',
                builder: (context, state) => const LibraryScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/queue',
                builder: (context, state) => const QueueScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/settings',
                builder: (context, state) => const SettingsScreen(),
              ),
            ],
          ),
        ],
      ),
    ],
  );
});
