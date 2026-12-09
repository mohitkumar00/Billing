import 'package:flutter/material.dart';
import '../../core/constants/design_tokens.dart';

/// Geometry-matched skeleton placeholder for Loading state (5 Mandatory UI States).
class SkeletonListView extends StatelessWidget {
  final int itemCount;
  final double itemHeight;

  const SkeletonListView({
    super.key,
    this.itemCount = 5,
    this.itemHeight = 76,
  });

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: itemCount,
      separatorBuilder: (_, __) => const SizedBox(height: DesignTokens.spaceMD),
      itemBuilder: (_, __) => Container(
        height: itemHeight,
        decoration: BoxDecoration(
          color: DesignTokens.surfaceCard,
          borderRadius: BorderRadius.circular(DesignTokens.radiusCard),
          border: Border.all(color: DesignTokens.borderSubtle),
        ),
        padding: const EdgeInsets.all(DesignTokens.spaceLG),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: DesignTokens.surfaceMuted,
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            const SizedBox(width: DesignTokens.spaceMD),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    height: 14,
                    width: 160,
                    decoration: BoxDecoration(
                      color: DesignTokens.surfaceMuted,
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    height: 11,
                    width: 100,
                    decoration: BoxDecoration(
                      color: DesignTokens.surfaceMuted,
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Guided empty state with icon badge, plain-language message, and primary CTA.
class EmptyStateView extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  const EmptyStateView({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 420),
        padding: const EdgeInsets.all(DesignTokens.spaceXL),
        decoration: BoxDecoration(
          color: DesignTokens.surfaceCard,
          borderRadius: BorderRadius.circular(DesignTokens.radiusCard),
          border: Border.all(
            color: DesignTokens.borderSubtle,
            width: 1.5,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 60,
              height: 60,
              decoration: BoxDecoration(
                color: DesignTokens.brandPrimarySoft,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Icon(icon, size: 30, color: Theme.of(context).colorScheme.primary),
            ),
            const SizedBox(height: DesignTokens.spaceLG),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: DesignTokens.spaceSM),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: DesignTokens.spaceLG),
              ElevatedButton.icon(
                onPressed: onAction,
                icon: const Icon(Icons.add_rounded, size: 20),
                label: Text(actionLabel!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Error state with plain-language message, optional domain code, Retry, and offline hint.
class ErrorStateView extends StatelessWidget {
  final String message;
  final String? errorCode;
  final bool offlineAvailable;
  final VoidCallback onRetry;

  const ErrorStateView({
    super.key,
    required this.message,
    this.errorCode,
    this.offlineAvailable = false,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 440),
        padding: const EdgeInsets.all(DesignTokens.spaceXL),
        decoration: BoxDecoration(
          color: DesignTokens.surfaceCard,
          borderRadius: BorderRadius.circular(DesignTokens.radiusCard),
          border: Border.all(color: DesignTokens.danger.withValues(alpha: 0.35)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: DesignTokens.dangerBg,
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(Icons.cloud_off_rounded, color: DesignTokens.danger, size: 28),
            ),
            const SizedBox(height: DesignTokens.spaceMD),
            Text(
              message,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (errorCode != null) ...[
              const SizedBox(height: 6),
              Text(
                'Code: $errorCode',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            if (offlineAvailable) ...[
              const SizedBox(height: 8),
              const StatusPill(
                label: 'Offline mode active — bills will sync later',
                color: DesignTokens.warning,
                backgroundColor: DesignTokens.warningBg,
                icon: Icons.offline_bolt_rounded,
              ),
            ],
            const SizedBox(height: DesignTokens.spaceLG),
            ElevatedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 20),
              label: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}

class StatusPill extends StatelessWidget {
  final String label;
  final Color color;
  final Color backgroundColor;
  final IconData? icon;

  const StatusPill({
    super.key,
    required this.label,
    required this.color,
    required this.backgroundColor,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(DesignTokens.radiusPill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: color,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// TextStyle helper enforcing tabular numerals on currency & quantities.
const TextStyle tabularMoneyStyle = TextStyle(
  fontFeatures: [FontFeature.tabularFigures()],
  fontWeight: FontWeight.w700,
  color: DesignTokens.textPrimary,
);
