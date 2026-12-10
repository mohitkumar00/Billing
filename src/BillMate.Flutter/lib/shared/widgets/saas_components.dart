import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../../core/constants/design_tokens.dart';
import '../theme/app_theme.dart';
import 'state_views.dart';

/// Consistent Minimal SaaS page header with title, subtitle, and right-aligned actions.
class SaasPageHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final List<Widget> actions;

  const SaasPageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.actions = const [],
  });

  @override
  Widget build(BuildContext context) {
    final bm = context.bm;
    return Wrap(
      spacing: DesignTokens.spaceMD,
      runSpacing: DesignTokens.spaceMD,
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(title, style: Theme.of(context).textTheme.headlineSmall),
            if (subtitle != null) ...[
              const SizedBox(height: 2),
              Text(
                subtitle!,
                style: TextStyle(fontSize: 13, color: bm.textSecondary),
              ),
            ],
          ],
        ),
        if (actions.isNotEmpty)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: actions,
          ),
      ],
    );
  }
}

/// Clean Minimal SaaS card with 1px subtle border and 8px-grid padding.
class SaasCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final VoidCallback? onTap;
  final Color? borderColor;
  final Color? backgroundColor;

  const SaasCard({
    super.key,
    required this.child,
    this.padding,
    this.onTap,
    this.borderColor,
    this.backgroundColor,
  });

  @override
  Widget build(BuildContext context) {
    final bm = context.bm;
    final content = padding != null ? Padding(padding: padding!, child: child) : child;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        boxShadow: bm.cardShadow,
      ),
      child: Material(
        color: backgroundColor ?? bm.surfaceCard,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: borderColor ?? bm.borderSubtle),
        ),
        clipBehavior: Clip.antiAlias,
        child: onTap == null
            ? content
            : InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: onTap,
                child: content,
              ),
      ),
    );
  }
}

/// Minimal SaaS KPI statistic card inspired by Stripe & Linear.
class SaasStatCard extends StatelessWidget {
  final String label;
  final String value;
  final String? subtitle;
  final IconData icon;
  final Color accentColor;
  final VoidCallback? onTap;
  final int index;

  const SaasStatCard({
    super.key,
    required this.label,
    required this.value,
    this.subtitle,
    required this.icon,
    required this.accentColor,
    this.onTap,
    this.index = 0,
  });

  @override
  Widget build(BuildContext context) {
    final bm = context.bm;
    return SaasCard(
      onTap: onTap,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: bm.textSecondary,
                  ),
                ),
              ),
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: 16, color: accentColor),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: tabularMoneyStyle.copyWith(
              fontSize: 24,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.5,
              color: bm.textPrimary,
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, color: bm.textMuted),
                  ),
                ),
                if (onTap != null)
                  Icon(Icons.arrow_forward_rounded, size: 13, color: bm.textMuted),
              ],
            ),
          ],
        ],
      ),
    )
        .animate(delay: (index * 45).ms)
        .fadeIn(duration: 220.ms, curve: Curves.easeOutCubic)
        .slideY(begin: 0.06, end: 0, duration: 220.ms, curve: Curves.easeOutCubic);
  }
}

/// Animated numeric counter for currency & metrics (250ms easeOutCubic).
class AnimatedMetricText extends StatelessWidget {
  final double value;
  final String Function(double) formatter;
  final TextStyle? style;

  const AnimatedMetricText({
    super.key,
    required this.value,
    required this.formatter,
    this.style,
  });

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: value),
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
      builder: (_, v, __) => Text(
        formatter(v),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style,
      ),
    );
  }
}

/// Stripe-style structured table container with uppercase header row.
class SaasTableCard extends StatelessWidget {
  final List<Widget> headers;
  final int itemCount;
  final IndexedWidgetBuilder rowBuilder;

  const SaasTableCard({
    super.key,
    required this.headers,
    required this.itemCount,
    required this.rowBuilder,
  });

  @override
  Widget build(BuildContext context) {
    final bm = context.bm;
    return Container(
      decoration: BoxDecoration(
        color: bm.surfaceCard,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: bm.borderSubtle),
        boxShadow: bm.cardShadow,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: bm.surfaceMuted.withValues(alpha: 0.65),
              border: Border(bottom: BorderSide(color: bm.borderSubtle)),
            ),
            child: Row(children: headers),
          ),
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: itemCount,
            separatorBuilder: (_, __) => Divider(height: 1, color: bm.borderSubtle),
            itemBuilder: rowBuilder,
          ),
        ],
      ),
    );
  }
}

/// Animated invoice / payment success banner or dialog body using flutter_animate.
class SuccessConfirmationBadge extends StatelessWidget {
  final String title;
  final String subtitle;

  const SuccessConfirmationBadge({
    super.key,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final bm = context.bm;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 64,
          height: 64,
          decoration: BoxDecoration(
            color: DesignTokens.successBg,
            shape: BoxShape.circle,
            border: Border.all(color: DesignTokens.success.withValues(alpha: 0.3)),
          ),
          child: const Icon(
            Icons.check_rounded,
            size: 34,
            color: DesignTokens.success,
          ),
        )
            .animate()
            .scale(
              begin: const Offset(0.5, 0.5),
              end: const Offset(1.0, 1.0),
              duration: 260.ms,
              curve: Curves.easeOutBack,
            )
            .fadeIn(duration: 180.ms),
        const SizedBox(height: 12),
        Text(
          title,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleLarge,
        ).animate(delay: 80.ms).fadeIn(duration: 180.ms),
        const SizedBox(height: 4),
        Text(
          subtitle,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: bm.textSecondary),
        ).animate(delay: 120.ms).fadeIn(duration: 180.ms),
      ],
    );
  }
}
