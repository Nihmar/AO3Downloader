/// Runtime settings and AO3 account/session endpoints.
library;

import '../../core/api_client.dart';

final class AuthStatus {
  const AuthStatus({required this.authenticated, this.username, this.cookieCount = 0});

  factory AuthStatus.fromJson(Map<String, dynamic> json) {
    return AuthStatus(
      authenticated: json['authenticated'] == true,
      username: json['username'] is String ? json['username'] as String : null,
      cookieCount: json['cookie_count'] is int ? json['cookie_count'] as int : int.tryParse('${json['cookie_count'] ?? ''}') ?? 0,
    );
  }

  final bool authenticated;
  final String? username;
  final int cookieCount;
}

final class RuntimeSettings {
  const RuntimeSettings({
    required this.minInterval,
    required this.timeout,
    required this.retries,
    required this.concurrency,
    required this.jobWorkers,
    required this.bulkLimit,
    required this.bulkMax,
    required this.bulkCollectMax,
    required this.userAgent,
  });

  factory RuntimeSettings.fromJson(Map<String, dynamic> json) {
    int intValue(String key, int fallback) {
      final value = json[key];
      if (value is int) return value;
      if (value is num) return value.toInt();
      return int.tryParse('${value ?? ''}') ?? fallback;
    }

    double doubleValue(String key, double fallback) {
      final value = json[key];
      if (value is num) return value.toDouble();
      return double.tryParse('${value ?? ''}') ?? fallback;
    }

    return RuntimeSettings(
      minInterval: doubleValue('min_interval', 5),
      timeout: doubleValue('timeout', 40),
      retries: intValue('retries', 2),
      concurrency: intValue('concurrency', 2),
      jobWorkers: intValue('job_workers', 2),
      bulkLimit: intValue('bulk_limit', 50),
      bulkMax: intValue('bulk_max', 200),
      bulkCollectMax: intValue('bulk_collect_max', 10000),
      userAgent: '${json['user_agent'] ?? ''}',
    );
  }

  final double minInterval;
  final double timeout;
  final int retries;
  final int concurrency;
  final int jobWorkers;
  final int bulkLimit;
  final int bulkMax;
  final int bulkCollectMax;
  final String userAgent;
}

final class SettingsRepository {
  SettingsRepository(this._client);

  final ApiClient _client;

  Future<RuntimeSettings> fetchRuntime() async {
    final json = await _client.getJson('/api/settings');
    final raw = json['runtime'];
    return RuntimeSettings.fromJson(
      raw is Map ? raw.map((key, value) => MapEntry('$key', value)) : const {},
    );
  }

  Future<void> updateRuntime(Map<String, dynamic> updates) async {
    await _client.putJson('/api/settings', body: updates);
  }

  Future<void> resetRuntime() async {
    await _client.postJson('/api/settings/reset');
  }

  Future<AuthStatus> authStatus() async {
    return AuthStatus.fromJson(await _client.getJson('/api/auth/status'));
  }

  Future<AuthStatus> login(String username, String password) async {
    await _client.postJson(
      '/api/auth/login',
      body: {'username': username, 'password': password},
    );
    return authStatus();
  }

  Future<AuthStatus> importCookie(String cookie) async {
    await _client.postJson('/api/auth/cookie', body: {'cookie': cookie});
    return authStatus();
  }

  Future<AuthStatus> verify() async {
    return AuthStatus.fromJson(await _client.postJson('/api/auth/verify'));
  }

  Future<AuthStatus> logout() async {
    return AuthStatus.fromJson(await _client.postJson('/api/auth/logout'));
  }
}
