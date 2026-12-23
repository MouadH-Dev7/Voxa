import 'package:flutter/material.dart' hide Text;

import 'package:voxa/app/localization/localized_text.dart';

import '../theme/tokens.dart';

/// A list row with a consistent 56–72dp height, optional leading artwork,
/// title/subtitle, and trailing actions.
class AppListTile extends StatelessWidget {
  final Widget? leading;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool selected;
  final bool dense;
  final bool showChevron;
  final EdgeInsetsGeometry? contentPadding;

  const AppListTile({
    super.key,
    this.leading,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.selected = false,
    this.dense = false,
    this.showChevron = false,
    this.contentPadding,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: AppLayout.listRowMin),
      child: ListTile(
        selected: selected,
        selectedTileColor: scheme.primaryContainer.withValues(alpha: 0.35),
        selectedColor: scheme.onSurface,
        contentPadding:
            contentPadding ??
            EdgeInsets.symmetric(
              horizontal: AppSpacing.lg,
              vertical: dense ? AppSpacing.xs : AppSpacing.sm,
            ),
        onTap: onTap,
        onLongPress: onLongPress,
        leading: leading,
        title: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: textTheme.bodyLarge?.copyWith(
            fontWeight: FontWeight.w500,
            color: onTap == null && onLongPress == null
                ? scheme.onSurface.withValues(alpha: AppOpacity.disabled)
                : scheme.onSurface,
          ),
        ),
        subtitle: subtitle == null
            ? null
            : Text(
                subtitle!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: textTheme.bodySmall,
              ),
        trailing:
            trailing ??
            (showChevron
                ? Icon(
                    Icons.chevron_left,
                    color: scheme.onSurfaceVariant,
                    size: AppIconSizes.sm,
                  )
                : null),
      ),
    );
  }
}
