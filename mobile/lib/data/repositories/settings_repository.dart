/// Runtime settings and AO3 account/session endpoints.
library;

import '../../core/api_client.dart';

final class AuthStatus {
  const AuthStatus({
    required this.authenticated,
    this.username,
    this.cookieCount = 0,
    this.supported = true,
  });

  factory AuthStatus.fromJson(Map<String, dynamic> json) {
    return AuthStatus(
      authenticated: json['authenticated'] == true,
      username: json['username'] is String ? json['username'] as String : null,
      cookieCount: json['cookie_count'] is int ? json['cookie_count'] as int : int.tryParse('${json['cookie_count'] ?? ''}') ?? 0,
      supported: json['supported'] != false,
    );
  }

  final bool authenticated;
  final String? username;
  final int cookieCount;
  final bool supported;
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
    this.ffnMinInterval = 5,
    this.ffnTimeout = 40,
    this.ffnRetries = 2,
    this.ffnConcurrency = 2,
    this.ffnJobWorkers = 2,
    this.wattpadMinInterval = 5,
    this.wattpadTimeout = 40,
    this.wattpadRetries = 2,
    this.wattpadConcurrency = 2,
    this.wattpadJobWorkers = 2,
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
      ffnMinInterval: doubleValue('ffn_min_interval', 5),
      ffnTimeout: doubleValue('ffn_timeout', 40),
      ffnRetries: intValue('ffn_retries', 2),
      ffnConcurrency: intValue('ffn_concurrency', 2),
      ffnJobWorkers: intValue('ffn_job_workers', 2),
      wattpadMinInterval: doubleValue('wattpad_min_interval', 5),
      wattpadTimeout: doubleValue('wattpad_timeout', 40),
      wattpadRetries: intValue('wattpad_retries', 2),
      wattpadConcurrency: intValue('wattpad_concurrency', 2),
      wattpadJobWorkers: intValue('wattpad_job_workers', 2),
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
  final double ffnMinInterval;
  final double ffnTimeout;
  final int ffnRetries;
  final int ffnConcurrency;
  final int ffnJobWorkers;
  final double wattpadMinInterval;
  final double wattpadTimeout;
  final int wattpadRetries;
  final int wattpadConcurrency;
  final int wattpadJobWorkers;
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

  String _authPath(String source, String action) {
    final normalized = source.trim().toLowerCase();
    return normalized == 'ao3' || normalized.isEmpty
        ? '/api/auth/$action'
        : '/api/auth/$normalized/$action';
  }

  Future<AuthStatus> authStatus({String source = 'ao3'}) async {
    return AuthStatus.fromJson(await _client.getJson(_authPath(source, 'status')));
  }

  Future<AuthStatus> login(
    String username,
    String password, {
    String source = 'ao3',
  }) async {
    await _client.postJson(
      _authPath(source, 'login'),
      body: {'username': username, 'password': password},
    );
    return authStatus(source: source);
  }

  Future<AuthStatus> importCookie(String cookie, {String source = 'ao3'}) async {
    await _client.postJson(_authPath(source, 'cookie'), body: {'cookie': cookie});
    return authStatus(source: source);
  }

  Future<AuthStatus> verify({String source = 'ao3'}) async {
    return AuthStatus.fromJson(await _client.postJson(_authPath(source, 'verify')));
  }

  Future<AuthStatus> logout({String source = 'ao3'}) async {
    return AuthStatus.fromJson(await _client.postJson(_authPath(source, 'logout')));
  }
}
