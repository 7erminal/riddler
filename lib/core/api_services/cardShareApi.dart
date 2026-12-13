import 'package:ridlers/core/utils/appLogger.dart';

/// Backend API endpoints for shared card access.
///
/// All methods are stubbed — they log and return placeholder values so the
/// app compiles and runs while the backend is being built. When the backend
/// is ready, replace the placeholder returns with actual [ApisCaller] calls.
class CardShareApi {
  CardShareApi._();

  static Future<Map<String, dynamic>?> shareCard({
    required String cardId,
    required String phone,
  }) async {
    _logStub('share_card');
    // TODO: Replace with actual API call when backend is ready.
    // final resp = await ApisCaller.instance.postData(
    //   path: '${ApiPaths.cardShares}',
    //   body: {'card_id': cardId, 'phone': phone},
    //   builder: (data) => data as Map<String, dynamic>,
    // );
    // return resp;
    return null;
  }

  static Future<List<dynamic>?> getCardShares() async {
    _logStub('get_card_shares');
    // TODO:
    // final resp = await ApisCaller.instance.getData(
    //   path: '${ApiPaths.cardShares}',
    //   builder: (data) => data as List<dynamic>,
    // );
    // return resp;
    return null;
  }

  static Future<Map<String, dynamic>?> acceptShare(String shareId) async {
    _logStub('accept_share');
    // TODO:
    // final resp = await ApisCaller.instance.postData(
    //   path: '${ApiPaths.cardShare}/$shareId/accept/',
    //   body: const {},
    //   builder: (data) => data as Map<String, dynamic>,
    // );
    // return resp;
    return null;
  }

  static Future<Map<String, dynamic>?> rejectShare(String shareId) async {
    _logStub('reject_share');
    // TODO:
    // final resp = await ApisCaller.instance.postData(
    //   path: '${ApiPaths.cardShare}/$shareId/reject/',
    //   body: const {},
    //   builder: (data) => data as Map<String, dynamic>,
    // );
    // return resp;
    return null;
  }

  static Future<Map<String, dynamic>?> requestWithdrawal({
    required String cardId,
    required double amount,
  }) async {
    _logStub('request_withdrawal');
    // TODO:
    // final resp = await ApisCaller.instance.postData(
    //   path: '${ApiPaths.cardShare}/$cardId/withdraw/',
    //   body: {'amount': amount},
    //   builder: (data) => data as Map<String, dynamic>,
    // );
    // return resp;
    return null;
  }

  static Future<Map<String, dynamic>?> approveWithdrawal(String requestId) async {
    _logStub('approve_withdrawal');
    // TODO:
    // final resp = await ApisCaller.instance.postData(
    //   path: '${ApiPaths.cardShare}/withdraw/$requestId/approve/',
    //   body: const {},
    //   builder: (data) => data as Map<String, dynamic>,
    // );
    // return resp;
    return null;
  }

  static Future<Map<String, dynamic>?> rejectWithdrawal(String requestId) async {
    _logStub('reject_withdrawal');
    // TODO:
    // final resp = await ApisCaller.instance.postData(
    //   path: '${ApiPaths.cardShare}/withdraw/$requestId/reject/',
    //   body: const {},
    //   builder: (data) => data as Map<String, dynamic>,
    // );
    // return resp;
    return null;
  }

  static Future<bool> verifyPhone(String phone) async {
    _logStub('verify_phone');
    return true; // placeholder — assume valid
  }

  static void _logStub(String operation) {
    AppLogger.instance.debug('api_stub_called', {
      'service': 'card_share',
      'operation': operation,
    });
  }
}
