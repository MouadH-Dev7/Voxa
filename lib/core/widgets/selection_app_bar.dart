import 'package:flutter/material.dart' hide Text;

import 'package:voxa/app/localization/localized_text.dart';
import 'package:voxa/app/theme/app_colors.dart';

import '../theme/tokens.dart' hide AppColors;

/// App bar shown while a list is in multi-selection mode.
class SelectionAppBar extends StatelessWidget implements PreferredSizeWidget {
  final int count;
  final VoidCallback onClose;
  final VoidCallback? onSelectAll;
  final List<Widget> actions;

  const SelectionAppBar({
    super.key,
    required this.count,
    required this.onClose,
    this.onSelectAll,
    this.actions = const [],
  });

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    return AppBar(
      leading: IconButton(
        icon: const Icon(Icons.close_rounded),
        color: AppColors.onSurface,
        tooltip: tr(context, 'إلغاء التحديد'),
        onPressed: onClose,
      ),
      title: Text(
        '$count محدد',
        style: const TextStyle(
          color: AppColors.onSurface,
          fontSize: 18,
          fontWeight: FontWeight.w500,
        ),
      ),
      actions: [
        if (onSelectAll != null)
          IconButton(
            icon: const Icon(Icons.select_all_rounded),
            color: AppColors.onSurface,
            tooltip: tr(context, 'تحديد الكل'),
            onPressed: onSelectAll,
          ),
        ...actions,
        const SizedBox(width: AppSpacing.xs),
      ],
      backgroundColor: AppColors.surfaceContainer,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
    );
  }
}
