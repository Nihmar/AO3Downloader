/// The kind of failure behind an [ApiException].
enum ApiErrorKind { network, server, invalidResponse }

/// A user-presentable error returned by the AO3Downloader server or network.
final class ApiException implements Exception {
  const ApiException(this.message, {this.kind = ApiErrorKind.server, this.statusCode});

  final String message;
  final ApiErrorKind kind;
  final int? statusCode;

  bool get isNetworkError => kind == ApiErrorKind.network;

  @override
  String toString() => message;
}

/// The caller cancelled the request before it finished.
final class RequestCancelledException implements Exception {
  const RequestCancelledException();
}
