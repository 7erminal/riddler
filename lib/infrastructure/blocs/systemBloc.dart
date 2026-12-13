import 'package:flutter/material.dart';
import 'package:ridlers/core/utils/appLogger.dart';
import 'package:ridlers/index.dart';

class SystemBloc with ChangeNotifier {
  String token = '';
  String errorMessage = '';
  UserModel user = UserModel();

  String phone = '';
  String displayName = '';
  bool isAuthenticated = false;

  void updateUser(dynamic newUser) {
    try {
      user = UserModel.fromJson(newUser);
      AppLogger.instance.debug('system_user_updated');
    } catch (error) {
      AppLogger.instance.error('system_user_update_failed', {
        'error_type': error.runtimeType.toString(),
      });
    }
    notifyListeners();
  }

  void updateToken(String newToken) {
    token = newToken;
    notifyListeners();
  }

  void updateErrorMessage(String newErrorMessage) {
    errorMessage = newErrorMessage;
    notifyListeners();
  }

  void updateUserPhone(String newPhone, String? newName) {
    phone = newPhone;
    if (newName != null && newName.isNotEmpty) {
      displayName = newName;
    }
    isAuthenticated = true;
    notifyListeners();
  }

  void clearData() {
    token = '';
    errorMessage = '';
    user = UserModel();
    phone = '';
    displayName = '';
    isAuthenticated = false;
    notifyListeners();
  }
}
