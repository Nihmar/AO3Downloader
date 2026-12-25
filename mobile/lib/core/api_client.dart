/// HTTP client for the local AO3Downloader FastAPI server.
library;

import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';

import '../data/models/server_meta.dart';
import 'api_exception.dart';

final class ApiDownloadResult {
  const ApiDownloadResult({required this.receivedBytes, required this.headers});

  final int receivedBytes;
  final Map<String, String> headers;
}

final class ApiClient {
  ApiClient({required String baseUrl, Dio? dio})
    : baseUrl = baseUrl,
      _dio =
          dio ??
          Dio(
            BaseOptions(
              baseUrl: baseUrl,
              connectTimeout: const Duration(seconds: 8),
              sendTimeout: const Duration(seconds: 20),
              receiveTimeout: const Duration(seconds: 120),
              headers: const {'Accept': 'application/json'},
              responseType: ResponseType.json,
            ),
          );

  final String baseUrl;
  final Dio _dio;

  Future<ServerMeta> fetchMeta() async {
    final json = await getJson('/api/meta');
    return ServerMeta.fromJson(json);
  }

  Future<Map<String, dynamic>> getJson(
    String path, {
    Map<String, dynamic>? query,
    CancelToken? cancelToken,
  }) {
    return _request(() => _dio.get<Object?>(path, queryParameters: query, cancelToken: cancelToken));
  }

  Future<Map<String, dynamic>> postJson(
    String path, {
    Object? body,
    CancelToken? cancelToken,
  }) {
    return _request(() => _dio.post<Object?>(path, data: body, cancelToken: cancelToken));
  }

  Future<Map<String, dynamic>> putJson(String path, {Object? body}) {
    return _request(() => _dio.put<Object?>(path, data: body));
  }

  Future<Map<String, dynamic>> deleteJson(String path) {
    return _request(() => _dio.delete<Object?>(path));
  }

  /// Downloads [path] to [savePath], returning the number of bytes written.
  Future<int> downloadToFile(
    String path,
    String savePath, {
    Map<String, dynamic>? query,
    void Function(int received, int total)? onProgress,
    CancelToken? cancelToken,
  }) async {
    try {
      final file = File(savePath);
      await file.parent.create(recursive: true);
      final tempPath = '$savePath.${DateTime.now().microsecondsSinceEpoch}.part';
      final tempFile = File(tempPath);
      try {
        await _dio.download(
          path,
          tempPath,
          queryParameters: query,
          cancelToken: cancelToken,
          onReceiveProgress: onProgress,
        );
        if (!await tempFile.exists()) {
          throw const ApiException(
            'The server returned an empty file.',
            kind: ApiErrorKind.invalidResponse,
          );
        }
        if (await file.exists()) await file.delete();
        await tempFile.rename(savePath);
        return await file.length();
      } finally {
        try {
          if (await tempFile.exists()) await tempFile.delete();
        } on FileSystemException {
          // Best-effort cleanup of a stale partial download.
        }
      }
    } on DioException catch (error) {
      if (error.type == DioExceptionType.cancel) {
        throw const RequestCancelledException();
      }
      if (error.response?.statusCode == 404) {
        throw const ApiException('File not found on the server.', statusCode: 404);
      }
      throw _mapDioError(error);
    } on ApiException {
      rethrow;
    } on FileSystemException catch (error) {
      throw ApiException('Could not save the file: ${error.message}');
    }
  }

  /// POSTs [body] to [path] and downloads the binary response to [savePath].
  ///
  /// Returns response headers (lower-cased) so callers can read metadata such
  /// as X-Exported-Works / X-Skipped-Works.
  Future<ApiDownloadResult> postDownloadToFile(
    String path,
    String savePath, {
    Object? body,
    void Function(int received, int total)? onProgress,
    CancelToken? cancelToken,
  }) async {
    try {
      final file = File(savePath);
      await file.parent.create(recursive: true);
      final tempPath = '$savePath.${DateTime.now().microsecondsSinceEpoch}.part';
      final tempFile = File(tempPath);
      try {
        final response = await _dio.download(
          path,
          tempPath,
          data: body,
          options: Options(
            method: 'POST',
            contentType: Headers.jsonContentType,
            // The server builds the whole archive before the first byte.
            receiveTimeout: const Duration(minutes: 10),
          ),
          cancelToken: cancelToken,
          onReceiveProgress: onProgress,
        );
        if (!await tempFile.exists()) {
          throw const ApiException(
            'The server returned an empty file.',
            kind: ApiErrorKind.invalidResponse,
          );
        }
        if (await file.exists()) await file.delete();
        await tempFile.rename(savePath);
        final headers = <String, String>{
          for (final entry in response.headers.map.entries)
            entry.key.toLowerCase(): entry.value.join(', '),
        };
        return ApiDownloadResult(
          receivedBytes: await file.length(),
          headers: headers,
        );
      } finally {
        try {
          if (await tempFile.exists()) await tempFile.delete();
        } on FileSystemException {
          // Best-effort cleanup of a stale partial download.
        }
      }
    } on DioException catch (error) {
      if (error.type == DioExceptionType.cancel) {
        throw const RequestCancelledException();
      }
      if (error.response?.statusCode == 404) {
        throw const ApiException('File not found on the server.', statusCode: 404);
      }
      throw _mapDioError(error);
    } on ApiException {
      rethrow;
    } on FileSystemException catch (error) {
      throw ApiException('Could not save the file: ${error.message}');
    }
  }

  Future<Map<String, dynamic>> _request(Future<Response<Object?>> Function() send) async {
    try {
      final response = await send();
      final data = _decodeResponse(response.data);
      if (data == null) {
        throw const ApiException(
          'The server returned an empty response.',
          kind: ApiErrorKind.invalidResponse,
        );
      }
      return data;
    } on DioException catch (error) {
      if (error.type == DioExceptionType.cancel) {
        throw const RequestCancelledException();
      }
      throw _mapDioError(error);
    } on ApiException {
      rethrow;
    } on Object catch (error) {
      throw ApiException(
        'Could not read the server response: $error',
        kind: ApiErrorKind.invalidResponse,
      );
    }
  }

  Map<String, dynamic>? _decodeResponse(Object? data) {
    if (data is Map<String, dynamic>) return data;
    if (data is Map) {
      return data.map((key, value) => MapEntry('$key', value));
    }
    if (data is String && data.trim().isNotEmpty) {
      final decoded = jsonDecode(data);
      if (decoded is Map) {
        return decoded.map((key, value) => MapEntry('$key', value));
      }
      throw const ApiException(
        'The server returned an unexpected response.',
        kind: ApiErrorKind.invalidResponse,
      );
    }
    if (data == null) return null;
    throw const ApiException(
      'The server returned an unexpected response.',
      kind: ApiErrorKind.invalidResponse,
    );
  }

  ApiException _mapDioError(DioException error) {
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return const ApiException(
          'Connection timed out. Check that the server is running and reachable over LAN or Tailscale.',
          kind: ApiErrorKind.network,
        );
      case DioExceptionType.connectionError:
      case DioExceptionType.unknown:
        if (error.response == null) {
          return const ApiException(
            'Could not reach the server. Check the address and that this device is on the same LAN or Tailscale network.',
            kind: ApiErrorKind.network,
          );
        }
        break;
      default:
        break;
    }
    final response = error.response;
    final status = response?.statusCode;
    String? detail;
    final data = response?.data;
    if (data is Map && data['detail'] != null) {
      detail = data['detail'].toString();
    } else if (response?.statusMessage != null && response!.statusMessage!.isNotEmpty) {
      detail = response.statusMessage;
    }
    if (status == null) {
      return ApiException(
        detail ?? 'Request failed: ${error.message ?? 'network error'}',
        kind: ApiErrorKind.network,
      );
    }
    return ApiException(
      detail ?? 'Server returned HTTP $status.',
      statusCode: status,
    );
  }

  void close({bool force = false}) {
    _dio.close(force: force);
  }
}
