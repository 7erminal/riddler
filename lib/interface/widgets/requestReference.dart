import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:ridlers/core/theme/appTheme.dart';

/// Displays a short support reference and copies the complete ID when tapped.
class RequestReference extends StatelessWidget {
  const RequestReference({super.key, required this.requestId});

  final String requestId;

  String get _trimmedId => requestId.trim();

  String get _shortId {
    final value = _trimmedId;
    return value.length <= 8 ? value : value.substring(0, 8);
  }

  @override
  Widget build(BuildContext context) {
    if (_trimmedId.isEmpty) return const SizedBox.shrink();

    return Semantics(
      button: true,
      label: 'Copy reference ID $_shortId',
      child: TextButton.icon(
        onPressed: () async {
          await Clipboard.setData(ClipboardData(text: _trimmedId));
          if (!context.mounted) return;
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            const SnackBar(content: Text('Reference copied')),
          );
        },
        icon: const Icon(Icons.copy_rounded, size: 14),
        label: Text('Reference: $_shortId'),
        style: TextButton.styleFrom(
          foregroundColor: AppTheme.inkSoft,
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          minimumSize: const Size(0, 32),
          textStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}
