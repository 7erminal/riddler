// import 'package:flutter/material.dart';
import 'package:ridlers/index.dart';

SystemBloc systemBloc = SystemBloc();
WalletBloc walletBloc = WalletBloc();
WalletService walletService = WalletService(walletBloc);
GroupWalletService groupWalletService = GroupWalletService(walletBloc);
CardShareService cardShareService = CardShareService(walletBloc);
SessionService sessionService = SessionService.instance;
AuthService authService = AuthService(sessionService: sessionService);

/// Named routes used across the app.
class AppRoutes {
  AppRoutes._();

  static const String splash = '/splash';
  static const String login = '/login';
  static const String home = '/home';
}
