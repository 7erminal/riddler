import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';

abstract class Exceptions {
  /// Request reference in the required precedence: response header, standard
  /// nested error object, then this request's generated ID. Legacy top-level
  /// request_id bodies are deliberately ignored.
  static String? requestId(dynamic error) {
    final responseId = responseRequestId(error);
    if (responseId != null) return responseId;
    if (error is! DioException) return null;

    try {
      // Only the interceptor's reserved extra is a known client-generated ID;
      // an arbitrary caller-supplied X-Request-Id header is not a fallback.
      return _nonEmptyString(
        error.requestOptions.extra['ridlers.requestId'],
      );
    } catch (_) {
      // Malformed adapter/request metadata must not obscure the original error.
    }
    return null;
  }

  /// Returns only an ID supplied by the server (header first, then the
  /// documented nested JSON body shape); it never returns the client fallback.
  static String? responseRequestId(dynamic error) {
    if (error is! DioException) return null;
    try {
      final response = error.response;
      if (response == null) return null;

      final headerId = _nonEmptyString(
        response.headers.value('X-Request-Id'),
      );
      if (headerId != null) return headerId;

      Object? data = response.data;
      if (data is String) {
        try {
          data = jsonDecode(data);
        } on FormatException {
          return null;
        }
      }
      if (data is Map) {
        final errorObject = data['error'];
        if (errorObject is Map) {
          return _nonEmptyString(errorObject['request_id']);
        }
      }
    } catch (_) {
      // Non-JSON response bodies and malformed headers are valid error cases.
    }
    return null;
  }

  static String? _nonEmptyString(Object? value) {
    if (value is! String) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static String errorMessage(dynamic e, {String? server}) {
    if (e is TimeoutException) {
      return 'Looks like the server is taking to long to respond.';
    }

    if (e is DioException) {
      if (e.error is SocketException) {
        return e.error.toString().replaceAll("SocketException: ", "");
      }

      final statusCode = e.response?.statusCode;

      switch (statusCode) {
        case 400:
          return 'Looks like you have an unstable network at the moment';
        case 403:
          return 'Forbidden';
        case 404:
          return 'Request page not found';
        default:
          return 'Cannot connect to server${server ?? e.toString().substring(0, e.toString().length < 30 ? e.toString().length : 30)}';
      }
    } else {
      return e.toString().substring(0, e.toString().length < 30 ? e.toString().length : 30);
    }
  }
}
