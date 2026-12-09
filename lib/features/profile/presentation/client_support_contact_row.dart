part of '../../../app/komekci_app.dart';

class _ContactRow extends StatelessWidget {
  const _ContactRow({
    required this.icon,
    required this.title,
    required this.value,
    this.onTap,
    this.featured = false,
    this.titleMaxLines,
    this.showTrailing = true,
    this.badgeCount = 0,
  });
  final IconData icon;
  final String title;
  final String value;
  final VoidCallback? onTap;
  final int? titleMaxLines;
  final bool showTrailing;
  final int badgeCount;

  /// Highlights the main entry (e.g. the guides) with an accent-tinted card.
  final bool featured;

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTokens;
    final radius = BorderRadius.circular(20);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: featured
            ? tokens.accent.withValues(alpha: .08)
            : tokens.surfaceElevated,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(
            color: featured
                ? tokens.accent.withValues(alpha: .28)
                : tokens.border,
          ),
        ),
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: featured
                        ? tokens.accent
                        : tokens.accent.withValues(alpha: .12),
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: AppIcon(
                    icon,
                    color: featured ? tokens.buttonText : tokens.accent,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: titleMaxLines,
                        overflow: titleMaxLines == null
                            ? null
                            : TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: tokens.textPrimary,
                        ),
                      ),
                      if (value.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          value,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.3,
                            color: tokens.textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (badgeCount > 0) ...[
                  const SizedBox(width: 8),
                  Container(
                    key: const ValueKey('support-unread-badge'),
                    constraints: const BoxConstraints(minWidth: 22),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.accent,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      badgeCount > 99 ? '99+' : '$badgeCount',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: tokens.buttonText,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
                if (onTap != null && showTrailing) ...[
                  const SizedBox(width: 10),
                  Container(
                    width: 32,
                    height: 32,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: tokens.textSecondary.withValues(alpha: .1),
                    ),
                    child: AppIcon(
                      Icons.arrow_outward,
                      size: 15,
                      color: tokens.textPrimary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
