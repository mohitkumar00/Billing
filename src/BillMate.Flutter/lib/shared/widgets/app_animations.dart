import 'package:flutter/material.dart';
import '../../core/constants/design_tokens.dart';
import '../theme/app_theme.dart';

/// Smooth directional gradient shimmer container for loading skeletons.
class AnimatedShimmer extends StatefulWidget {
  final Widget child;
  const AnimatedShimmer({super.key, required this.child});

  @override
  State<AnimatedShimmer> createState() => _AnimatedShimmerState();
}

class _AnimatedShimmerState extends State<AnimatedShimmer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bm = context.bm;
    final base = bm.surfaceMuted;
    final highlight = bm.isDark
        ? const Color(0xFF2D2F3A)
        : const Color(0xFFFFFFFF);

    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, child) {
        final slide = _ctrl.value * 2.4 - 1.2;
        return ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (bounds) => LinearGradient(
            begin: Alignment(slide - 0.8, -0.2),
            end: Alignment(slide + 0.8, 0.2),
            colors: [base, highlight, base],
            stops: const [0.1, 0.5, 0.9],
          ).createShader(bounds),
          child: child,
        );
      },
      child: widget.child,
    );
  }
}

/// Tactile press-scale wrapper for POS tiles, PIN keys, and action cards.
class TactilePressScale extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final double pressedScale;
  final BorderRadius? borderRadius;

  const TactilePressScale({
    super.key,
    required this.child,
    this.onTap,
    this.pressedScale = 0.97,
    this.borderRadius,
  });

  @override
  State<TactilePressScale> createState() => _TactilePressScaleState();
}

class _TactilePressScaleState extends State<TactilePressScale> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: widget.onTap == null ? null : (_) => setState(() => _pressed = true),
      onTapUp: widget.onTap == null ? null : (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _pressed ? widget.pressedScale : 1.0,
        duration: const Duration(milliseconds: 90),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}

/// Subtle entrance animation for cards and sections.
class FadeSlideIn extends StatelessWidget {
  final Widget child;
  final Duration duration;

  const FadeSlideIn({
    super.key,
    required this.child,
    this.duration = const Duration(milliseconds: 240),
  });

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: duration,
      curve: Curves.easeOutCubic,
      builder: (_, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(
          offset: Offset(0, 8 * (1 - value)),
          child: child,
        ),
      ),
      child: child,
    );
  }
}

/// Smoothly switches between Loading, Error, Empty, and Content states.
class AsyncStateSwitcher extends StatelessWidget {
  final bool loading;
  final String? error;
  final bool isEmpty;
  final Widget loadingWidget;
  final Widget errorWidget;
  final Widget emptyWidget;
  final Widget contentWidget;

  const AsyncStateSwitcher({
    super.key,
    required this.loading,
    required this.error,
    required this.isEmpty,
    required this.loadingWidget,
    required this.errorWidget,
    required this.emptyWidget,
    required this.contentWidget,
  });

  @override
  Widget build(BuildContext context) {
    final Widget child;
    if (loading) {
      child = KeyedSubtree(key: const ValueKey('loading'), child: loadingWidget);
    } else if (error != null) {
      child = KeyedSubtree(key: const ValueKey('error'), child: errorWidget);
    } else if (isEmpty) {
      child = KeyedSubtree(key: const ValueKey('empty'), child: emptyWidget);
    } else {
      child = KeyedSubtree(key: const ValueKey('content'), child: contentWidget);
    }

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      child: child,
    );
  }
}

/// Consistent floating toast/snackbar helpers for success, error, and info feedback.
abstract final class AppToast {
  static void showSuccess(BuildContext context, String message) {
    _show(context, message, DesignTokens.success, Icons.check_circle_rounded);
  }

  static void showError(BuildContext context, String message) {
    _show(context, message, DesignTokens.danger, Icons.error_outline_rounded);
  }

  static void showInfo(BuildContext context, String message) {
    _show(context, message, DesignTokens.info, Icons.info_outline_rounded);
  }

  static void _show(
    BuildContext context,
    String message,
    Color bg,
    IconData icon,
  ) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: bg,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          content: Row(
            children: [
              Icon(icon, color: Colors.white, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  message,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w500),
                ),
              ),
            ],
          ),
        ),
      );
  }
}

/// Standardized keyboard-aware modal bottom sheet wrapper.
Future<T?> showAppBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: context.bm.surfaceCard,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        20,
        20,
        MediaQuery.viewInsetsOf(ctx).bottom + 20,
      ),
      child: builder(ctx),
    ),
  );
}
