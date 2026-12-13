import 'package:ridlers/index.dart';

class ApiFetcher {
  ApiFetcher._();

  static final ApiFetcher _instance = ApiFetcher._();
  static ApiFetcher get instance => _instance;

  Future<dynamic> register({
    required String username,
    required String password,
    required String firstName,
    required String lastName,
    required String email,
    required String phoneNumber,
  }) async {
    try {
      final response = await ApiServices.register(
        username: username,
        password: password,
        firstName: firstName,
        lastName: lastName,
        email: email,
        phoneNumber: phoneNumber,
      );

      _logResponse('register', response);
      if (_isSuccessfulResponse(response)) {
        await sessionService.rotateAfterSuccessfulLogin();
        systemBloc.updateToken(response['result']);
        await userDetails(token: response['result']);
      }

      return response;
    } catch (error) {
      _logFailure('register', error);
      return null;
    }
  }

  Future<dynamic> login({
    required String username,
    required String password,
  }) async {
    try {
      final response = await ApiServices.login(
        username: username,
        password: password,
      );

      _logResponse('login', response);
      if (_isSuccessfulResponse(response)) {
        await sessionService.rotateAfterSuccessfulLogin();
        systemBloc.updateToken(response['result']);
        await userDetails(token: response['result']);
      }

      return response;
    } catch (error) {
      _logFailure('login', error);
      return null;
    }
  }

  Future<dynamic> userDetails({required String token}) async {
    try {
      final response = await ApiServices.userDetails(token: token);

      _logResponse('user_details', response);
      if (_isSuccessfulResponse(response)) {
        systemBloc.updateUser(response['result']);
      }

      return response;
    } catch (error) {
      _logFailure('user_details', error);
      return null;
    }
  }

  Future<dynamic> postCurrency({
    required String currencyName,
    required String currencyCode,
    required String currencySymbol,
  }) async {
    try {
      final response = await ApiServices.addCurrency(
        currencyName: currencyName,
        currencyCode: currencyCode,
        currencySymbol: currencySymbol,
      );

      _logResponse('add_currency', response);
      return response;
    } catch (error) {
      _logFailure('add_currency', error);
      return null;
    }
  }

  void _logResponse(String operation, dynamic response) {
    AppLogger.instance.debug('api_fetcher_response', {
      'operation': operation,
      'success': _isSuccessfulResponse(response),
    });
  }

  void _logFailure(String operation, Object? error) {
    AppLogger.instance.error('api_fetcher_failed', {
      'operation': operation,
      'error_type': error?.runtimeType.toString() ?? 'Null',
    });
  }

  static bool _isSuccessfulResponse(dynamic response) {
    if (response is ServerFailure) return false;
    return response["statusCode"] == 200 || response["statusCode"] == 201;
  }
}
