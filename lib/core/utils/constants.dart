import 'package:flutter/material.dart';
import 'package:ridlers/core/api_services/gatewayClient.dart';
import 'package:ridlers/core/services/tokenStore.dart';
import 'package:ridlers/core/services/walletRemote.dart';
import 'package:ridlers/index.dart';

SystemBloc systemBloc = SystemBloc();
WalletBloc walletBloc = WalletBloc();
GatewayClient gatewayClient = GatewayClient.instance;
WalletService walletService = WalletService(
  walletBloc,
  remote: WalletRemote(client: gatewayClient),
);
GroupWalletService groupWalletService = GroupWalletService(walletBloc);
CardShareService cardShareService = CardShareService(walletBloc);
SessionService sessionService = SessionService.instance;
AuthService authService = AuthService(
  sessionService: sessionService,
  client: gatewayClient,
  // Right after sign-in, bring the customer's wallets down from the server.
  onSignedIn: () => walletService.load(),
);

/// Lets code outside a widget (such as the expired-session handler) navigate.
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

/// Switches the app to keystore-backed token storage and wires the
/// "signed out by the server" handler. Called once from `main`.
void configureGateway() {
  gatewayClient.useTokenStore(SecureTokenStore());
  gatewayClient.onSessionExpired = () async {
    await authService.handleExpiredSession();
    navigatorKey.currentState?.pushNamedAndRemoveUntil(
      AppRoutes.login,
      (_) => false,
    );
  };
}

/// Named routes used across the app.
class AppRoutes {
  AppRoutes._();

  static const String splash = '/splash';
  static const String login = '/login';
  static const String home = '/home';
}
