import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ridlers/core/api_services/gatewayClient.dart';
import 'package:ridlers/core/errors/failures.dart';
import 'package:ridlers/core/services/authService.dart';
import 'package:ridlers/core/services/sessionService.dart';
import 'package:ridlers/core/services/storageService.dart';
import 'package:ridlers/core/services/tokenStore.dart';

import 'gateway_test_support.dart';

Map<String, dynamic> _session(String token) => {
  'AccessToken': token,
  'TokenType': 'Bearer',
  'ExpiresIn': 3600,
  'Customer': {'CustomerId': '7342911', 'Name': 'Ama Mensah', 'Phone': '0241234567'},
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeGateway gateway;
  late GatewayClient client;
  late MemoryTokenStore store;
  late AuthService auth;
  var signedIn = 0;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    gateway = FakeGateway();
    store = MemoryTokenStore();
    client = GatewayClient(dio: dioWith(gateway), tokenStore: store);
    signedIn = 0;
    final sessions = SessionService();
    await sessions.initialize();
    auth = AuthService(
      sessionService: sessions,
      client: client,
      onSignedIn: () async => signedIn++,
    );
  });

  test('login keeps the token and phone, never the PIN', () async {
    gateway.on('POST /v1/auth/login', (_) => FakeGateway.ok(_session('tok-1')));
    expect(await auth.login(phone: '0241234567', pin: '1234'), isNull);

    expect(await auth.isLoggedIn(), isTrue);
    expect((await store.read())!.accessToken, 'tok-1');
    final saved = (await StorageService.getUser())!;
    expect(saved['phone'], '0241234567');
    expect(saved.toString().contains('1234'), isFalse);
    expect(signedIn, 1);
  });

  test('a wrong PIN throws a ServerFailure carrying the request id', () async {
    gateway.on(
      'POST /v1/auth/login',
      (_) => FakeGateway.fail(401, 'invalid_credentials', 'Incorrect phone number or PIN'),
    );
    await expectLater(
      auth.login(phone: '0241234567', pin: '0000'),
      throwsA(
        isA<ServerFailure>()
            .having((e) => e.message, 'message', 'Incorrect phone number or PIN')
            .having((e) => e.requestId, 'requestId', 'req-invalid_credentials'),
      ),
    );
    expect(await auth.isLoggedIn(), isFalse);
  });

  test('sign-up needs a name and sends nothing when it is missing', () async {
    final problem = await auth.createAccount(phone: '0241234567', pin: '1234', name: ' ');
    expect(problem, isNotNull);
    expect(gateway.seen, isEmpty);
  });

  test('sign-up creates the account and signs in', () async {
    gateway.on('POST /v1/auth/register', (_) => FakeGateway.json(201, {
      'Success': true,
      'StatusMessage': 'created',
      'Result': _session('tok-2'),
    }));
    expect(await auth.createAccount(phone: '0241234567', pin: '1234', name: 'Ama'), isNull);
    expect(gateway.seen.single.body['Name'], 'Ama');
    expect(await auth.isLoggedIn(), isTrue);
  });

  test('verifyPin asks the server and is false for a wrong PIN', () async {
    gateway.on('POST /v1/auth/login', (r) {
      return r.body['Pin'] == '1234'
          ? FakeGateway.ok(_session('tok-1'))
          : FakeGateway.fail(401, 'invalid_credentials', 'Incorrect');
    });
    await auth.login(phone: '0241234567', pin: '1234');
    expect(await auth.verifyPin('1234'), isTrue);
    expect(await auth.verifyPin('9999'), isFalse);
  });

  test('logout ends the server session and clears the device', () async {
    gateway.on('POST /v1/auth/login', (_) => FakeGateway.ok(_session('tok-1')));
    gateway.on('POST /v1/auth/logout', (_) => FakeGateway.ok({}));
    await auth.login(phone: '0241234567', pin: '1234');
    await auth.logout();

    expect(gateway.seen.last.path, '/v1/auth/logout');
    expect(await auth.isLoggedIn(), isFalse);
    expect(await store.read(), isNull);
    expect(await StorageService.getUser(), isNull);
  });
}
