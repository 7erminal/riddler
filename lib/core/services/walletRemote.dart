import 'package:ridlers/core/api_services/gatewayClient.dart';
import 'package:ridlers/infrastructure/models/transactionModel.dart';
import 'package:ridlers/infrastructure/models/walletModel.dart';

/// The result of a gateway call: a value, or a message to show the user and
/// the request ID support can search for.
class RemoteOutcome<T> {
  const RemoteOutcome.ok(T this.value) : error = null, requestId = null;
  const RemoteOutcome.failed(String this.error, {this.requestId})
    : value = null;

  final T? value;
  final String? error;
  final String? requestId;

  bool get ok => error == null;
}

/// Converts between the app's wallet models (amounts in cedis, percentages
/// out of 100) and the wallet service's (amounts in pesewas, basis points).
class WalletMapper {
  WalletMapper._();

  static int minor(double amount) => (amount * 100).round();

  static double major(num minorUnits) => minorUnits / 100;

  static final RegExp _colorPattern = RegExp(
    r'^(#[0-9A-Fa-f]{6}|[a-z][a-z0-9_]{0,15})$',
  );

  /// The wallet service only accepts `#RRGGBB` or a short lowercase name.
  static String color(String value) =>
      _colorPattern.hasMatch(value) ? value : 'mint';

  /// Builds a [Wallet] from `GET /v1/wallets/:id` (summary + pockets) and the
  /// wallet's allocation rule (`null` when none is set yet).
  static Wallet toWallet(
    Map<String, dynamic> detail,
    Map<String, dynamic>? rule,
    Map<String, String>? meta,
  ) {
    final items = <String, Map<String, dynamic>>{};
    for (final raw in (rule?['Items'] as List<dynamic>? ?? const [])) {
      final item = Map<String, dynamic>.from(raw as Map);
      items[item['PocketId'] as String] = item;
    }
    final figures = rule?['Mode'] == 'fixed_priority';
    final splitMode = rule != null
        ? (figures ? 'figures' : 'percent')
        : (meta?['splitMode'] ?? 'percent');

    final pockets = <SubWallet>[];
    for (final raw in (detail['Pockets'] as List<dynamic>? ?? const [])) {
      final p = Map<String, dynamic>.from(raw as Map);
      if (p['Status'] != null && p['Status'] != 'active') continue;
      final item = items[p['Id'] as String];
      final bp = (item?['PercentBp'] as num?)?.toInt() ?? 0;
      final fixed = (item?['FixedAmountMinor'] as num?)?.toInt();
      pockets.add(
        SubWallet(
          id: p['Id'] as String,
          title: p['Name'] as String? ?? 'Pocket',
          purpose: p['Purpose'] as String? ?? '',
          percentage: figures ? 0 : bp / 100,
          color: p['Color'] as String? ?? 'mint',
          balance: major((p['BalanceMinor'] as num?) ?? 0),
          allocation: figures && fixed != null ? major(fixed) : null,
          priority: (item?['Priority'] as num?)?.toInt() ?? 1,
          createdAt:
              DateTime.tryParse(p['CreatedAt'] as String? ?? '') ??
              DateTime.now(),
        ),
      );
    }

    return Wallet(
      id: detail['Id'] as String,
      name: detail['Name'] as String? ?? 'My Wallet',
      color: meta?['color'] ?? 'mint',
      subWallets: pockets,
      totalBalance: major((detail['TotalBalanceMinor'] as num?) ?? 0),
      splitMode: splitMode,
      createdAt:
          DateTime.tryParse(detail['CreatedAt'] as String? ?? '') ??
          DateTime.now(),
    );
  }

  /// The allocation rule body (`PUT .../allocation-rule`) for [wallet].
  ///
  /// Percentage wallets send each pocket's share in basis points; "figures"
  /// wallets send a fixed amount per deposit, filled in priority order. Pockets
  /// with nothing to claim are left out. Priorities are renumbered 1..n so the
  /// service's "distinct priority" rule always holds.
  static Map<String, dynamic> ruleBody(Wallet wallet) {
    if (wallet.splitMode == 'figures') {
      final ordered = [...wallet.subWallets]
        ..sort((a, b) {
          final byPriority = a.priority.compareTo(b.priority);
          return byPriority != 0 ? byPriority : a.createdAt.compareTo(b.createdAt);
        });
      final items = <Map<String, dynamic>>[];
      for (final pocket in ordered) {
        final amount = minor(pocket.allocation ?? 0);
        if (amount <= 0) continue;
        items.add({
          'PocketId': pocket.id,
          'Priority': items.length + 1,
          'FixedAmountMinor': amount,
        });
      }
      return {'Mode': 'fixed_priority', 'Items': items};
    }
    final items = <Map<String, dynamic>>[];
    for (final pocket in wallet.subWallets) {
      final bp = (pocket.percentage * 100).round();
      if (bp <= 0) continue;
      items.add({
        'PocketId': pocket.id,
        'Priority': items.length + 1,
        'PercentBp': bp,
      });
    }
    return {'Mode': 'percentage', 'Items': items};
  }

  /// Wallet history entry -> the app's [WalletTransaction]. Only deposits and
  /// withdrawals are shown; internal moves return `null`.
  static WalletTransaction? toTransaction(Map<String, dynamic> item) {
    final type = item['Type'] as String?;
    if (type != 'deposit' && type != 'withdrawal') return null;
    if (item['Status'] != null && item['Status'] != 'posted') return null;
    return WalletTransaction(
      id: item['Id'] as String,
      walletId: item['WalletId'] as String,
      type: type == 'deposit' ? 'in' : 'out',
      amount: major((item['AmountMinor'] as num?) ?? 0),
      note: item['Description'] as String? ?? '',
      createdAt:
          DateTime.tryParse(
            (item['PostedAt'] ?? item['CreatedAt'] ?? '') as String,
          ) ??
          DateTime.now(),
    );
  }
}

/// Wallet operations on the gateway (`/v1/wallets/...`).
///
/// The server keeps the real balances and the double-entry ledger; the app
/// shows what it returns. Methods never throw: a failure comes back as a
/// [RemoteOutcome] with a message for the user.
class WalletRemote {
  WalletRemote({GatewayClient? client, this.currency = 'GHS'})
    : _client = client ?? GatewayClient.instance;

  final GatewayClient _client;
  final String currency;

  /// True when a customer is signed in, so wallet data should come from the
  /// server. When false the app keeps working on the device only.
  Future<bool> get isActive => _client.hasSession();

  RemoteOutcome<T> _fail<T>(GatewayResponse r) => RemoteOutcome<T>.failed(
    r.message.isEmpty ? 'Something went wrong. Please try again.' : r.message,
    requestId: r.requestId,
  );

  Future<RemoteOutcome<List<Wallet>>> fetchWallets(
    Map<String, Map<String, String>> meta,
  ) async {
    final list = await _client.get('/v1/wallets');
    if (!list.success) return _fail(list);
    final wallets = <Wallet>[];
    final summaries = list.resultList
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .where((w) => w['Kind'] == 'personal')
        .toList();
    final loaded = await Future.wait(
      summaries.map((s) => fetchWallet(s['Id'] as String, meta)),
    );
    for (final outcome in loaded) {
      if (!outcome.ok) return RemoteOutcome.failed(outcome.error!, requestId: outcome.requestId);
      wallets.add(outcome.value!);
    }
    wallets.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return RemoteOutcome.ok(wallets);
  }

  Future<RemoteOutcome<Wallet>> fetchWallet(
    String id,
    Map<String, Map<String, String>> meta,
  ) async {
    final results = await Future.wait([
      _client.get('/v1/wallets/$id'),
      _client.get('/v1/wallets/$id/allocation-rule'),
    ]);
    final detail = results[0];
    final rule = results[1];
    if (!detail.success || detail.resultMap == null) return _fail(detail);
    if (!rule.success) return _fail(rule);
    return RemoteOutcome.ok(
      WalletMapper.toWallet(detail.resultMap!, rule.resultMap, meta[id]),
    );
  }

  Future<RemoteOutcome<Wallet>> createWallet(String name) async {
    final r = await _client.post(
      '/v1/wallets',
      body: {'Name': name, 'Currency': currency, 'Kind': 'personal'},
    );
    final summary = r.resultMap;
    if (!r.success || summary == null) return _fail(r);
    return RemoteOutcome.ok(
      WalletMapper.toWallet({...summary, 'Pockets': const []}, null, null),
    );
  }

  Future<RemoteOutcome<void>> renameWallet(String id, String name) async {
    final r = await _client.patch('/v1/wallets/$id', body: {'Name': name});
    return r.success ? const RemoteOutcome.ok(null) : _fail(r);
  }

  /// The service only archives an empty wallet.
  Future<RemoteOutcome<void>> archiveWallet(String id) async {
    final r = await _client.post('/v1/wallets/$id/archive', body: const {});
    return r.success ? const RemoteOutcome.ok(null) : _fail(r);
  }

  Future<RemoteOutcome<String>> createPocket(
    String walletId, {
    required String name,
    required String purpose,
    required String color,
  }) async {
    final r = await _client.post(
      '/v1/wallets/$walletId/pockets',
      body: {
        'Name': name,
        'Purpose': purpose,
        'Color': WalletMapper.color(color),
      },
    );
    final id = r.resultMap?['Id'] as String?;
    if (!r.success || id == null) return _fail(r);
    return RemoteOutcome.ok(id);
  }

  Future<RemoteOutcome<void>> updatePocket(
    String walletId,
    SubWallet pocket,
  ) async {
    final r = await _client.patch(
      '/v1/wallets/$walletId/pockets/${pocket.id}',
      body: {
        'Name': pocket.title,
        'Purpose': pocket.purpose,
        'Color': WalletMapper.color(pocket.color),
      },
    );
    return r.success ? const RemoteOutcome.ok(null) : _fail(r);
  }

  Future<RemoteOutcome<void>> archivePocket(
    String walletId,
    String pocketId,
  ) async {
    final r = await _client.post(
      '/v1/wallets/$walletId/pockets/$pocketId/archive',
      body: const {'SweepToMain': true},
    );
    return r.success ? const RemoteOutcome.ok(null) : _fail(r);
  }

  Future<RemoteOutcome<void>> putRule(Wallet wallet) async {
    final r = await _client.put(
      '/v1/wallets/${wallet.id}/allocation-rule',
      body: WalletMapper.ruleBody(wallet),
    );
    return r.success ? const RemoteOutcome.ok(null) : _fail(r);
  }

  /// Puts [amount] (cedis) into the wallet. The wallet's allocation rule
  /// splits it across the pockets on the server. [idempotencyKey] makes a
  /// retry of the same tap safe: the money moves once.
  Future<RemoteOutcome<void>> deposit(
    String walletId, {
    required double amount,
    required String description,
    required String idempotencyKey,
  }) async {
    final r = await _client.post(
      '/v1/wallets/$walletId/deposits',
      idempotencyKey: idempotencyKey,
      body: {
        'AmountMinor': WalletMapper.minor(amount),
        'Description': description,
      },
    );
    return r.success ? const RemoteOutcome.ok(null) : _fail(r);
  }

  /// Takes [amount] (cedis) out of the main balance, or out of [pocketId].
  Future<RemoteOutcome<void>> withdraw(
    String walletId, {
    required double amount,
    String? pocketId,
    required String description,
    required String idempotencyKey,
  }) async {
    final r = await _client.post(
      '/v1/wallets/$walletId/withdrawals',
      idempotencyKey: idempotencyKey,
      body: {
        'AmountMinor': WalletMapper.minor(amount),
        if (pocketId != null) 'PocketId': pocketId,
        'Description': description,
      },
    );
    return r.success ? const RemoteOutcome.ok(null) : _fail(r);
  }

  Future<RemoteOutcome<List<WalletTransaction>>> transactions(
    String walletId, {
    int limit = 50,
  }) async {
    final r = await _client.get(
      '/v1/wallets/$walletId/transactions',
      query: {'limit': '$limit'},
    );
    if (!r.success) return _fail(r);
    final out = <WalletTransaction>[];
    for (final raw in r.resultList) {
      if (raw is! Map) continue;
      final tx = WalletMapper.toTransaction(Map<String, dynamic>.from(raw));
      if (tx != null) out.add(tx);
    }
    return RemoteOutcome.ok(out);
  }
}
