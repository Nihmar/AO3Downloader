/// Bottom-navigation shell for the four top-level sections.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'dart:async';

import '../../core/notifications.dart';
import '../queue/jobs_monitor.dart';
import '../reader/reader_providers.dart';
import '../update/update_providers.dart';
import '../update/update_widgets.dart';

final class AppShell extends ConsumerStatefulWidget {
  const AppShell({required this.navigationShell, super.key});

  final StatefulNavigationShell navigationShell;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

final class _AppShellState extends ConsumerState<AppShell> {
  late final AppLifecycleListener _lifecycle;

  void _checkForAppUpdate() => unawaited(ref.read(appUpdateProvider.notifier).checkAutomatically());

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _checkForAppUpdate);
    JobNotificationService.pendingRoute.addListener(_onNotificationRoute);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(jobsMonitorProvider.notifier).start();
      unawaited(ref.read(readerRepositoryProvider).flushPendingProgress());
      _onNotificationRoute();
      _checkForAppUpdate();
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    JobNotificationService.pendingRoute.removeListener(_onNotificationRoute);
    super.dispose();
  }

  void _onNotificationRoute() {
    final route = JobNotificationService.pendingRoute.value;
    if (route == null) return;
    JobNotificationService.pendingRoute.value = null;
    if (mounted) context.go(route);
  }

  @override
  Widget build(BuildContext context) {
    final monitor = ref.watch(jobsMonitorProvider);
    final pendingCount = monitor.jobs.where((job) => job.isPending).length;
    Widget icon(IconData data) {
      return Badge.count(
        count: pendingCount,
        isLabelVisible: pendingCount > 0,
        child: Icon(data),
      );
    }

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const UpdateBanner(),
            Expanded(child: widget.navigationShell),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: widget.navigationShell.currentIndex,
        onDestinationSelected: (index) {
          widget.navigationShell.goBranch(
            index,
            initialLocation: index == widget.navigationShell.currentIndex,
          );
        },
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.search_outlined),
            selectedIcon: const Icon(Icons.search),
            label: 'Search',
          ),
          NavigationDestination(
            icon: const Icon(Icons.library_books_outlined),
            selectedIcon: const Icon(Icons.library_books),
            label: 'Library',
          ),
          NavigationDestination(
            icon: icon(Icons.download_outlined),
            selectedIcon: icon(Icons.download),
            label: 'Queue',
          ),
          NavigationDestination(
            icon: const Icon(Icons.settings_outlined),
            selectedIcon: const Icon(Icons.settings),
            label: 'Settings',
          ),
        ],
      ),
    );
  }
}
