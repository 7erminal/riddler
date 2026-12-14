import 'package:flutter/material.dart';
import 'package:ridlers/index.dart';

class SplashRouter extends StatefulWidget {
  const SplashRouter({super.key});

  static const String id = AppRoutes.splash;

  @override
  State<SplashRouter> createState() => _SplashRouterState();
}

class _SplashRouterState extends State<SplashRouter>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  late Animation<double> _fade;
  late Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );
    _fade = CurvedAnimation(parent: _ctrl, curve: Curves.easeOut);
    // A small settle (0.96 -> 1.0), no bounce. Skipped when the user asks the
    // system to reduce motion (see build).
    _scale = Tween<double>(begin: 0.96, end: 1.0)
        .animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeOut));
    _ctrl.forward();
    _navigate();
  }

  Future<void> _navigate() async {
    // Decide who is signed in first: wallet data comes from the server only
    // for a signed-in customer.
    final loggedIn = await authService.isLoggedIn();
    if (loggedIn) await authService.restoreUser();
    await walletService.load();
    await cardShareService.load();
    if (!mounted) return;
    await Future.delayed(const Duration(milliseconds: 600));
    if (!mounted) return;

    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => loggedIn ? const MainShell() : const LoginScreen(),
      ),
    );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: Center(
          child: FadeTransition(
            opacity: _fade,
            child: ScaleTransition(
              scale: MediaQuery.disableAnimationsOf(context)
                  ? const AlwaysStoppedAnimation<double>(1)
                  : _scale,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.center,
                    children: [
                      Container(
                        width: 112,
                        height: 112,
                        decoration: BoxDecoration(
                          color: AppTheme.primary,
                          borderRadius: BorderRadius.circular(34),
                          border: Border.all(
                            color: AppTheme.outline,
                            width: 4,
                          ),
                          boxShadow: AppTheme.stickerShadow(
                            AppTheme.stickerShadowColor,
                            dy: 8,
                          ),
                        ),
                        child: const Icon(
                          Icons.savings_rounded,
                          color: AppTheme.ink,
                          size: 54,
                        ),
                      ),
                      Positioned(
                        right: -14,
                        bottom: -14,
                        child: Container(
                          width: 46,
                          height: 46,
                          decoration: BoxDecoration(
                            color: AppTheme.mint,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: AppTheme.outline,
                              width: 3,
                            ),
                          ),
                          child: const Icon(
                            Icons.attach_money_rounded,
                            color: AppTheme.ink,
                            size: 24,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 30),
                  const Text(
                    'Ridlers',
                    style: TextStyle(
                      fontSize: 42,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.ink,
                      letterSpacing: -1,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Your money, split into pockets.',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.inkSoft,
                    ),
                  ),
                  const SizedBox(height: 44),
                  SizedBox(
                    width: 28,
                    height: 28,
                    child: CircularProgressIndicator(
                      strokeWidth: 3,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        AppTheme.ink,
                      ),
                      backgroundColor: AppTheme.divider,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
