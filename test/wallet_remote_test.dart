import 'package:flutter_test/flutter_test.dart';

import 'package:ridlers/core/api_services/gatewayClient.dart';
import 'package:ridlers/core/services/tokenStore.dart';
import 'package:ridlers/core/services/walletRemote.dart';
import 'package:ridlers/infrastructure/models/walletModel.dart';

import 'gateway_test_support.dart';

Wallet _wallet(String mode, List<SubWallet> pockets) => Wallet(
  id: 'w1',
  name: 'Main',
  color: 'mint',
  splitMode: mode,
  subWallets: pockets,
  createdAt: DateTime(2026),
);

SubWallet _pocket(
  String id, {
  double pct = 0,
  double? allocation,
  int priority = 1,
}) => SubWallet(
  id: id,
  title: id,
  purpose: '',
  percentage: pct,
  color: 'mint',
  allocation: allocation,
  priority: priority,
  createdAt: DateTime(2026),
);

void main() {
  group('WalletMapper', () {
    test('money converts to whole pesewas without float drift', () {
      expect(WalletMapper.minor(10.1), 1010);
      expect(WalletMapper.minor(0.29), 29);
      expect(WalletMapper.minor(1234.56), 123456);
      expect(WalletMapper.major(1010), 10.1);
    });

    test('percentage wallets become basis points, zero shares skipped', () {
      final body = WalletMapper.ruleBody(
        _wallet('percent', [_pocket('a', pct: 25.5), _pocket('b'), _pocket('c', pct: 10)]),
      );
      expect(body['Mode'], 'percentage');
      final items = body['Items'] as List;
      expect(items, hasLength(2));
      expect(items[0]['PercentBp'], 2550);
      expect(items[1]['PercentBp'], 1000);
      expect({items[0]['Priority'], items[1]['Priority']}, hasLength(2));
    });

    test('figures wallets become fixed amounts in distinct priority order', () {
      final body = WalletMapper.ruleBody(
        _wallet('figures', [
          _pocket('late', allocation: 5, priority: 2),
          _pocket('first', allocation: 20, priority: 1),
          _pocket('dup', allocation: 3, priority: 2),
        ]),
      );
      expect(body['Mode'], 'fixed_priority');
      final items = body['Items'] as List;
      expect(items.map((i) => i['PocketId']).first, 'first');
      expect(items.map((i) => i['Priority']).toList(), [1, 2, 3]);
      expect(items.first['FixedAmountMinor'], 2000);
      expect(items.first.containsKey('PercentBp'), isFalse);
    });

    test('an empty wallet sends an empty rule', () {
      final body = WalletMapper.ruleBody(_wallet('percent', const []));
      expect(body['Items'], isEmpty);
    });

    test('colours the service would reject fall back to a safe one', () {
      expect(WalletMapper.color('#A1B2C3'), '#A1B2C3');
      expect(WalletMapper.color('mint'), 'mint');
      expect(WalletMapper.color('Not A Colour!'), 'mint');
    });

    test('a server wallet and its rule become an app wallet', () {
      final wallet = WalletMapper.toWallet(
        {
          'Id': 'w1',
          'Name': 'Main',
          'TotalBalanceMinor': 10000,
          'CreatedAt': '2026-12-01T10:00:00Z',
          'Pockets': [
            {'Id': 'p1', 'Name': 'Rent', 'Color': 'mint', 'BalanceMinor': 2500, 'Status': 'active'},
            {'Id': 'p2', 'Name': 'Old', 'Color': 'mint', 'BalanceMinor': 0, 'Status': 'archived'},
          ],
        },
        {
          'Mode': 'percentage',
          'Items': [
            {'PocketId': 'p1', 'Priority': 1, 'PercentBp': 2500},
          ],
        },
        {'color': 'sky'},
      );
      expect(wallet.totalBalance, 100);
      expect(wallet.color, 'sky');
      expect(wallet.subWallets, hasLength(1));
      expect(wallet.subWallets.single.percentage, 25);
      expect(wallet.subWallets.single.balance, 25);
      expect(wallet.mainBalance, 75);
    });

    test('only deposits and withdrawals show in history', () {
      WalletTransaction? tx(String type, [String status = 'posted']) =>
          WalletMapper.toTransaction({
            'Id': 't',
            'WalletId': 'w1',
            'Type': type,
            'Status': status,
            'AmountMinor': 1550,
            'PostedAt': '2026-12-01T10:00:00Z',
          });
      expect(tx('deposit')!.type, 'in');
      expect(tx('deposit')!.amount, 15.5);
      expect(tx('withdrawal')!.type, 'out');
      expect(tx('transfer'), isNull);
      expect(tx('deposit', 'pending'), isNull);
    });
  });

  group('WalletRemote', () {
    late FakeGateway gateway;
    late WalletRemote remote;

    setUp(() async {
      gateway = FakeGateway();
      final client = GatewayClient(
        dio: dioWith(gateway),
        tokenStore: MemoryTokenStore(),
      );
      await client.saveSession('tok', 3600);
      remote = WalletRemote(client: client);
    });

    test('is inactive without a signed-in customer', () async {
      final signedOut = WalletRemote(
        client: GatewayClient(dio: dioWith(gateway), tokenStore: MemoryTokenStore()),
      );
      expect(await signedOut.isActive, isFalse);
      expect(await remote.isActive, isTrue);
    });

    test('a deposit sends pesewas and the idempotency key', () async {
      gateway.on('POST /v1/wallets/w1/deposits', (_) => FakeGateway.ok({}));
      final out = await remote.deposit(
        'w1',
        amount: 12.34,
        description: 'From Savings',
        idempotencyKey: 'abcdefgh-1234',
      );
      expect(out.ok, isTrue);
      final call = gateway.seen.single;
      expect(call.body['AmountMinor'], 1234);
      expect(call.headers['Idempotency-Key'], 'abcdefgh-1234');
    });

    test('a refused withdrawal comes back as a message and request id', () async {
      gateway.on(
        'POST /v1/wallets/w1/withdrawals',
        (_) => FakeGateway.fail(422, 'insufficient_funds', 'Not enough money'),
      );
      final out = await remote.withdraw(
        'w1',
        amount: 5,
        description: 'x',
        idempotencyKey: 'abcdefgh-1234',
      );
      expect(out.ok, isFalse);
      expect(out.error, 'Not enough money');
      expect(out.requestId, 'req-insufficient_funds');
    });

    test('archiving a pocket sweeps its balance to the main balance', () async {
      gateway.on('POST /v1/wallets/w1/pockets/p1/archive', (_) => FakeGateway.ok({}));
      await remote.archivePocket('w1', 'p1');
      expect(gateway.seen.single.body['SweepToMain'], true);
    });
  });
}
