import 'package:dio/dio.dart';
import 'package:ridlers/core/api_services/requestTracingConfig.dart';
import 'package:ridlers/core/api_services/requestTracingInterceptor.dart';
import 'package:ridlers/core/services/sessionService.dart';
import 'package:ridlers/core/utils/appLogger.dart';
import 'package:ridlers/index.dart';

class ApisCaller {
  ApisCaller._() {
    dio = Dio(
      BaseOptions(
        receiveDataWhenStatusError: true,
        connectTimeout: const Duration(seconds: 60), // 60 seconds
        receiveTimeout: const Duration(seconds: 60), // 60 seconds
      ),
    )..interceptors.add(
        RequestTracingInterceptor(
          sessionService: SessionService.instance,
          config: RequestTracingConfig.fromEnvironment(),
        ),
      );
  }

  static final instance = ApisCaller._();

  late Dio dio;

  Options _options({Map<String, dynamic>? headers, String? traceId}) => Options(
    headers: headers,
    extra: traceId == null
        ? null
        : {RequestTraceKeys.traceIdExtra: traceId},
  );

  void _logFailure(String method, Object? error) {
    final status = error is DioException ? error.response?.statusCode : null;
    final fields = <String, Object?>{
      'method': method,
      'error_type': error?.runtimeType.toString() ?? 'Null',
      if (status != null) 'status': status,
    };
    if (status != null && status < 500) {
      AppLogger.instance.warning('api_call_failed', fields);
    } else {
      AppLogger.instance.error('api_call_failed', fields);
    }
  }

  // get data from api
  Future<T> getData<T>({
    required String path,
    Map<String, String>? queryParameters,
    required T Function(dynamic data) builder,
    Map<String, dynamic>? headers,
    String? traceId,
  }) async {
    try {
      Response response = await dio.get(
        path,
        queryParameters: queryParameters,
        options: _options(headers: headers, traceId: traceId),
      );
      return builder(response.data);
    } catch (e) {
      _logFailure('GET', e);
      final errorMessage = Exceptions.errorMessage(e);
      final failure = ServerFailure(
        message: errorMessage,
        requestId: Exceptions.requestId(e),
      );
      return builder(failure);
    }
  }

  // post data to api
  Future<T> postData<T>({
    required String path,
    dynamic queryParameters,
    Map<String, dynamic>? body,
    required T Function(dynamic data) builder,
    Map<String, dynamic>? headers,
    String? traceId,
  }) async {
    try {
      Response response = await dio.post(
        path,
        data: queryParameters ?? body,
        options: _options(headers: headers, traceId: traceId),
      );
      return builder(response.data);
    } catch (e) {
      _logFailure('POST', e);
      final errorMessage = Exceptions.errorMessage(e);
      final failure = ServerFailure(
        message: errorMessage,
        requestId: Exceptions.requestId(e),
      );
      return builder(failure);
    }
  }

  // put data to api
  Future<T> putData<T>({
    required String path,
    Map<String, String>? queryParameters,
    Map<String, dynamic>? body,
    required T Function(dynamic data) builder,
    Map<String, dynamic>? headers,
    String? traceId,
  }) async {
    try {
      Response response = await dio.put(
        path,
        queryParameters: queryParameters,
        data: body,
        options: _options(headers: headers, traceId: traceId),
      );
      return builder(response.data);
    } catch (e) {
      _logFailure('PUT', e);
      final errorMessage = Exceptions.errorMessage(e);
      final failure = ServerFailure(
        message: errorMessage,
        requestId: Exceptions.requestId(e),
      );
      return builder(failure);
    }
  }

  // patch data to api
  Future<T> patchData<T>({
    required String path,
    Map<String, String>? queryParameters,
    Map<String, dynamic>? body,
    required T Function(dynamic data) builder,
    Map<String, dynamic>? headers,
    String? traceId,
  }) async {
    try {
      Response response = await dio.patch(
        path,
        queryParameters: queryParameters,
        data: body,
        options: _options(headers: headers, traceId: traceId),
      );
      return builder(response.data);
    } catch (e) {
      _logFailure('PATCH', e);
      final errorMessage = Exceptions.errorMessage(e);
      final failure = ServerFailure(
        message: errorMessage,
        requestId: Exceptions.requestId(e),
      );
      return builder(failure);
    }
  }

  // delete data from api
  Future<T> deleteData<T>({
    required String path,
    Map<String, String>? queryParameters,
    required T Function(dynamic data) builder,
    Map<String, dynamic>? headers,
    String? traceId,
  }) async {
    try {
      Response response = await dio.delete(
        path,
        queryParameters: queryParameters,
        options: _options(headers: headers, traceId: traceId),
      );
      return builder(response.data);
    } catch (e) {
      _logFailure('DELETE', e);
      final errorMessage = Exceptions.errorMessage(e);
      final failure = ServerFailure(
        message: errorMessage,
        requestId: Exceptions.requestId(e),
      );
      return builder(failure);
    }
  }
}
