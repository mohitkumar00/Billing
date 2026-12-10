import 'package:flutter/material.dart';
import '../../core/constants/design_tokens.dart';
import '../theme/app_theme.dart';
import 'app_animations.dart';

/// Geometry-matched animated shimmer skeleton for Loading state (5 Mandatory UI States).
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
    final bm = context.bm;
    return AnimatedShimmer(
      child: ListView.separated(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: itemCount,
        separatorBuilder: (_, __) => const SizedBox(height: DesignTokens.spaceMD),
        itemBuilder: (_, __) => Container(
          height: itemHeight,
          decoration: BoxDecoration(
            color: bm.surfaceCard,
            borderRadius: BorderRadius.circular(DesignTokens.radiusCard),
            border: Border.all(color: bm.borderSubtle),
          ),
          padding: const EdgeInsets.all(DesignTokens.spaceLG),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: bm.surfaceMuted,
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
                        color: bm.surfaceMuted,
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      height: 11,
                      width: 100,
                      decoration: BoxDecoration(
                        color: bm.surfaceMuted,
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Geometry-matched animated skeleton grid for Dashboard KPI cards.
class SkeletonKpiGrid extends StatelessWidget {
  const SkeletonKpiGrid({super.key});

  @override
  Widget build(BuildContext context) {
    final bm = context.bm;
    return AnimatedShimmer(
      child: LayoutBuilder(
        builder: (_, c) {
          final cols = c.maxWidth >= 900 ? 4 : 2;
          return GridView.count(
            crossAxisCount: cols,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: DesignTokens.spaceMD,
            crossAxisSpacing: DesignTokens.spaceMD,
            childAspectRatio: cols == 4 ? 1.85 : 1.55,
            children: List.generate(
              4,
              (_) => Container(
                decoration: BoxDecoration(
                  color: bm.surfaceCard,
                  borderRadius: BorderRadius.circular(DesignTokens.radiusCard),
                  border: Border.all(color: bm.borderSubtle),
                ),
                padding: const EdgeInsets.all(DesignTokens.spaceLG),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      height: 12,
                      width: 90,
                      decoration: BoxDecoration(
                        color: bm.surfaceMuted,
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                    Container(
                      height: 22,
                      width: 120,
                      decoration: BoxDecoration(
                        color: bm.surfaceMuted,
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                    Container(
                      height: 10,
                      width: 70,
                      decoration: BoxDecoration(
                        color: bm.surfaceMuted,
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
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
    final bm = context.bm;
    final primary = Theme.of(context).colorScheme.primary;
    return Center(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 420),
        padding: const EdgeInsets.all(DesignTokens.spaceXL),
        decoration: BoxDecoration(
          color: bm.surfaceCard,
          borderRadius: BorderRadius.circular(DesignTokens.radiusCard),
          border: Border.all(color: bm.borderSubtle),
          boxShadow: bm.cardShadow,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    primary.withValues(alpha: 0.16),
                    primary.withValues(alpha: 0.04),
                  ],
                ),
              ),
              child: Center(
                child: Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: bm.primarySoft,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(icon, size: 28, color: primary),
                ),
              ),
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
    final bm = context.bm;
    return Center(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 440),
        padding: const EdgeInsets.all(DesignTokens.spaceXL),
        decoration: BoxDecoration(
          color: bm.surfaceCard,
          borderRadius: BorderRadius.circular(DesignTokens.radiusCard),
          border: Border.all(color: DesignTokens.danger.withValues(alpha: 0.35)),
          boxShadow: bm.cardShadow,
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
