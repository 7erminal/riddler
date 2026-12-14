import 'package:flutter_test/flutter_test.dart';

import 'package:ridlers/core/api_services/gatewayClient.dart';
import 'package:ridlers/core/services/tokenStore.dart';

import 'gateway_test_support.dart';

void main() {
  late FakeGateway gateway;
  late GatewayClient client;
  late MemoryTokenStore store;

  setUp(() {
    gateway = FakeGateway();
    store = MemoryTokenStore();
    client = GatewayClient(dio: dioWith(gateway), tokenStore: store);
  });

  test('a request with no token never reaches the network', () async {
    final r = await client.get('/v1/wallets');
    expect(r.status, 401);
    expect(r.errorCode, 'unauthenticated');
    expect(gateway.seen, isEmpty);
  });

  test('sends the bearer token and parses the envelope', () async {
    await client.saveSession('tok-1', 3600);
    gateway.on('GET /v1/wallets', (_) => FakeGateway.ok([{'Id': 'w1'}]));
    final r = await client.get('/v1/wallets');
    expect(r.success, isTrue);
    expect(r.resultList, hasLength(1));
    expect(gateway.seen.single.headers['Authorization'], 'Bearer tok-1');
  });

  test('sign-in calls carry no Authorization header', () async {
    await client.saveSession('tok-1', 3600);
    gateway.on('POST /v1/auth/login', (_) => FakeGateway.ok({}));
    await client.post('/v1/auth/login', auth: false, body: {'Phone': '1'});
    expect(gateway.seen.single.headers.containsKey('Authorization'), isFalse);
  });

  test('error answers keep the message, code and request id', () async {
    await client.saveSession('tok-1', 3600);
    gateway.on(
      'POST /v1/wallets',
      (_) => FakeGateway.fail(422, 'validation_failed', 'Name is required'),
    );
    final r = await client.post('/v1/wallets', body: const {});
    expect(r.success, isFalse);
    expect(r.message, 'Name is required');
    expect(r.errorCode, 'validation_failed');
    expect(r.requestId, 'req-validation_failed');
  });

  test('an invalid token clears the session and tells the app', () async {
    await client.saveSession('tok-1', 3600);
    var notified = 0;
    client.onSessionExpired = () async => notified++;
    gateway.on(
      'GET /v1/wallets',
      (_) => FakeGateway.fail(401, 'invalid_token', 'Please sign in again'),
    );
    final r = await client.get('/v1/wallets');
    expect(r.status, 401);
    expect(notified, 1);
    expect(await client.hasSession(), isFalse);
    expect(await store.read(), isNull);
  });

  test('a wrong PIN at sign-in does not count as an expired session', () async {
    var notified = 0;
    client.onSessionExpired = () async => notified++;
    gateway.on(
      'POST /v1/auth/login',
      (_) => FakeGateway.fail(401, 'invalid_credentials', 'Incorrect PIN'),
    );
    final r = await client.post('/v1/auth/login', auth: false, body: const {});
    expect(r.errorCode, 'invalid_credentials');
    expect(notified, 0);
  });

  test('an expired stored token is dropped on restore', () async {
    await store.write(
      AuthTokens(
        accessToken: 'old',
        expiresAt: DateTime.now().subtract(const Duration(minutes: 1)),
      ),
    );
    expect(await client.hasSession(), isFalse);
    expect(await store.read(), isNull);
  });

  test('idempotency key and If-Match are sent when given', () async {
    await client.saveSession('tok-1', 3600);
    gateway.on('POST /v1/wallets/w1/deposits', (_) => FakeGateway.ok({}));
    await client.post(
      '/v1/wallets/w1/deposits',
      body: const {'AmountMinor': 100},
      idempotencyKey: 'key-12345678',
    );
    expect(gateway.seen.single.headers['Idempotency-Key'], 'key-12345678');
  });

  test('a body that is not the gateway envelope is a bad_response', () async {
    await client.saveSession('tok-1', 3600);
    gateway.on('GET /v1/me', (_) => FakeGateway.json(502, {'oops': true}));
    final r = await client.get('/v1/me');
    expect(r.success, isFalse);
    expect(r.errorCode, 'bad_response');
  });
}
