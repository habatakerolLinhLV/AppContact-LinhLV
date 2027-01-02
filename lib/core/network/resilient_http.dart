import 'dart:async';

import 'package:dio/dio.dart';

/// Shared network resilience helper: configures sensible timeouts for weak
/// mobile/Wi-Fi networks and retries transient network or 5xx/429 failures
/// with exponential backoff while immediately propagating auth (401/403) and
/// sync-token expiry (400/404/410) errors.
class ResilientHttp {
  ResilientHttp._();

  static Dio createDio({
    Duration connectTimeout = const Duration(seconds: 10),
    Duration receiveTimeout = const Duration(seconds: 20),
    Duration sendTimeout = const Duration(seconds: 15),
  }) {
    return Dio(
      BaseOptions(
        connectTimeout: connectTimeout,
        receiveTimeout: receiveTimeout,
        sendTimeout: sendTimeout,
      ),
    );
  }

  static bool isTransient(DioException e) {
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.connectionError:
      case DioExceptionType.unknown:
        return true;
      case DioExceptionType.badResponse:
        final code = e.response?.statusCode;
        return code == 408 ||
            code == 429 ||
            code == 500 ||
            code == 502 ||
            code == 503 ||
            code == 504;
      case DioExceptionType.badCertificate:
      case DioExceptionType.cancel:
        return false;
      default:
        return true;
    }
  }

  static Future<T> withRetry<T>(
    Future<T> Function() action, {
    int maxAttempts = 3,
    Duration initialDelay = const Duration(milliseconds: 400),
  }) async {
    var attempt = 0;
    var delay = initialDelay;
    while (true) {
      attempt++;
      try {
        return await action();
      } on DioException catch (e) {
        if (attempt >= maxAttempts || !isTransient(e)) {
          rethrow;
        }
        if (delay > Duration.zero) {
          await Future<void>.delayed(delay);
          delay *= 2;
        }
      }
    }
  }
}
