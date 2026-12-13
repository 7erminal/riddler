import 'package:ridlers/index.dart';

/// Backend API endpoints for group wallets.
///
/// All methods are stubbed — they return [ServerFailure] placeholders so the
/// app compiles and runs while the backend is being built. When the backend
/// is ready, replace the placeholder return values with actual [ApisCaller]
/// calls.
class GroupWalletApi {
  GroupWalletApi._();

  static Future<Map<String, dynamic>?> createGroupWallet({
    required String name,
    required String color,
    required List<Map<String, dynamic>> members,
  }) async {
    _logStub('create_group_wallet');
    // TODO: Replace with actual API call when backend is ready.
    // final body = {'name': name, 'color': color, 'members': members};
    // final resp = await ApisCaller.instance.postData(
    //   path: '${ApiPaths.groupWallets}',
    //   body: body,
    //   builder: (data) => data as Map<String, dynamic>,
    // );
    // return resp;
    return null; // placeholder — backend not connected
  }

  static Future<List<dynamic>?> getGroupWallets() async {
    _logStub('get_group_wallets');
    // TODO:
    // final resp = await ApisCaller.instance.getData(
    //   path: '${ApiPaths.groupWallets}',
    //   builder: (data) => data as List<dynamic>,
    // );
    // return resp;
    return null;
  }

  static Future<Map<String, dynamic>?> getGroupWallet(String id) async {
    _logStub('get_group_wallet');
    // TODO:
    // final resp = await ApisCaller.instance.getData(
    //   path: '${ApiPaths.groupWallet}/$id/',
    //   builder: (data) => data as Map<String, dynamic>,
    // );
    // return resp;
    return null;
  }

  static Future<Map<String, dynamic>?> inviteMember({
    required String walletId,
    required String phone,
  }) async {
    _logStub('invite_member');
    // TODO:
    // final resp = await ApisCaller.instance.postData(
    //   path: '${ApiPaths.groupWallet}/$walletId/invite/',
    //   body: {'phone': phone},
    //   builder: (data) => data as Map<String, dynamic>,
    // );
    // return resp;
    return null;
  }

  static Future<void> removeMember({
    required String walletId,
    required String memberId,
  }) async {
    _logStub('remove_member');
    // TODO:
    // await ApisCaller.instance.deleteData(
    //   path: '${ApiPaths.groupWallet}/$walletId/members/$memberId/',
    //   builder: (data) => data,
    // );
  }

  static Future<Map<String, dynamic>?> acceptInvite({
    required String walletId,
    required String phone,
  }) async {
    _logStub('accept_invite');
    // TODO:
    // final resp = await ApisCaller.instance.postData(
    //   path: '${ApiPaths.groupWallet}/$walletId/accept/',
    //   body: {'phone': phone},
    //   builder: (data) => data as Map<String, dynamic>,
    // );
    // return resp;
    return null;
  }

  static Future<Map<String, dynamic>?> rejectInvite({
    required String walletId,
    required String phone,
  }) async {
    _logStub('reject_invite');
    // TODO:
    // final resp = await ApisCaller.instance.postData(
    //   path: '${ApiPaths.groupWallet}/$walletId/reject/',
    //   body: {'phone': phone},
    //   builder: (data) => data as Map<String, dynamic>,
    // );
    // return resp;
    return null;
  }

  static Future<bool> verifyPhone(String phone) async {
    _logStub('verify_phone');
    // TODO:
    // final resp = await ApisCaller.instance.getData(
    //   path: '${ApiPaths.verifyPhone}$phone/',
    //   builder: (data) => data as Map<String, dynamic>,
    // );
    // return resp != null;
    return true; // placeholder — assume valid
  }

  static void _logStub(String operation) {
    AppLogger.instance.debug('api_stub_called', {
      'service': 'group_wallet',
      'operation': operation,
    });
  }
}
