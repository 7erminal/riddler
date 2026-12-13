import 'package:flutter_test/flutter_test.dart';

import 'package:ridlers/core/utils/appLogger.dart';

void main() {
  test('redacts sensitive fields and retains only the newest 200 records', () {
    final logger = AppLogger.instance;
    logger.ringBuffer.clear();

    logger.debug('safe_test', {
      'Authorization': 'Bearer do-not-log',
      'Cookie': 'session=cookie-value',
      'api_token': 'token-value',
      'client_secret': 'secret-value',
      'profile': {'pin': '1234', 'password': 'password-value', 'display': 'safe'},
      'request_body': {'account': 'do-not-log-body'},
      'queryParameters': {'email': 'name@example.com'},
      'parameters': {'pin': '4321'},
    });
    final firstRecord = logger.ringBuffer.lines.single;
    expect(firstRecord, contains('[REDACTED]'));
    expect(firstRecord, isNot(contains('do-not-log')));
    expect(firstRecord, isNot(contains('cookie-value')));
    expect(firstRecord, isNot(contains('token-value')));
    expect(firstRecord, isNot(contains('secret-value')));
    expect(firstRecord, isNot(contains('1234')));
    expect(firstRecord, isNot(contains('password-value')));
    expect(firstRecord, isNot(contains('do-not-log-body')));
    expect(firstRecord, isNot(contains('name@example.com')));
    expect(firstRecord, isNot(contains('4321')));
    expect(firstRecord, contains('"display":"safe"'));

    for (var index = 0; index < 205; index++) {
      logger.debug('buffer_test', {'index': index});
    }
    expect(logger.ringBuffer.lines, hasLength(200));
    expect(logger.ringBuffer.lines.last, contains('204'));
  });
}
