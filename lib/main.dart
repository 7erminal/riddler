import 'package:flutter/material.dart';
import 'package:ridlers/index.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  await sessionService.initialize();
  configureGateway();
  await gatewayClient.restore();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.dark,
    systemNavigationBarColor: AppTheme.background,
    systemNavigationBarDividerColor: AppTheme.background,
    systemNavigationBarIconBrightness: Brightness.dark,
  ));
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => systemBloc),
        ChangeNotifierProvider(create: (_) => walletBloc),
      ],
      child: const MyApp(),
    ),
  );
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: navigatorKey,
      title: 'Ridlers',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.theme,
      navigatorObservers: [SessionActivityNavigatorObserver(sessionService)],
      builder: (context, child) => SessionLifecycleListener(
        sessionService: sessionService,
        child: AppBackdrop(child: child ?? const SizedBox.shrink()),
      ),
      initialRoute: SplashRouter.id,
      routes: {
        SplashRouter.id: (_) => const SplashRouter(),
        LoginScreen.id: (_) => const LoginScreen(),
      },
    );
  }
}
