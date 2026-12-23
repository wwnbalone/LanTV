import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// Numeric channel zap HUD displayed while entering digits 0-9.
class ZapNumberHud extends StatelessWidget {
  const ZapNumberHud({super.key, required this.digits});

  final String digits;

  @override
  Widget build(BuildContext context) {
    if (digits.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
      decoration: BoxDecoration(
        color: AppTheme.surface.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.accent, width: 1.5),
      ),
      child: Text(
        digits,
        style: const TextStyle(
          fontSize: 34,
          fontWeight: FontWeight.w800,
          letterSpacing: 3,
          color: AppTheme.accent,
        ),
      ),
    );
  }
}
