import 'package:flutter/material.dart';
import 'package:ridlers/core/theme/appTheme.dart';

/// The flat, cool canvas behind every route. The cartoon character comes from
/// the chunky ink outlines and hard sticker shadows on the content, so the
/// background stays a single quiet colour.
class AppBackdrop extends StatelessWidget {
  final Widget child;

  const AppBackdrop({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return ColoredBox(color: AppTheme.background, child: child);
  }
}
