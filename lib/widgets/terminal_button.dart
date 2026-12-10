import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Square, neon-framed transport control used by the player.
class TerminalIconButton extends StatelessWidget {
  const TerminalIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.active = false,
    this.prominent = false,
    this.size = 44,
    this.iconSize = 22,
    this.activeColor,
    this.inactiveColor,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool active;
  final bool prominent;
  final double size;
  final double iconSize;
  final Color? activeColor;
  final Color? inactiveColor;

  bool get _enabled => onPressed != null;

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;
    final Color resolvedActive = activeColor ?? colors.accentCyan;
    final Color resolvedInactive = inactiveColor ?? colors.accentPink;
    final bool contrast = colors.isContrast;

    final Color iconColor = !_enabled
        ? colors.textSecondary.withValues(alpha: 0.35)
        : prominent
        ? (active ? colors.onAccent : resolvedActive)
        : (active
              ? resolvedActive
              : resolvedInactive.withValues(alpha: 0.85));

    final Color background = !_enabled
        ? Colors.transparent
        : prominent
        ? (active
              ? resolvedActive
              : resolvedActive.withValues(alpha: contrast ? 0.14 : 0.07))
        : (active
              ? resolvedActive.withValues(alpha: contrast ? 0.18 : 0.1)
              : colors.bgOverlay.withValues(alpha: 0.52));

    final Color borderColor = !_enabled
        ? colors.textPrimary.withValues(alpha: 0.07)
        : prominent
        ? resolvedActive.withValues(alpha: active ? 0.95 : (contrast ? 0.8 : 0.5))
        : active
        ? resolvedActive.withValues(alpha: 0.9)
        : resolvedInactive.withValues(alpha: contrast ? 0.45 : 0.3);

    final List<BoxShadow> glow = _enabled && (active || prominent)
        ? <BoxShadow>[
            BoxShadow(
              color: resolvedActive.withValues(
                alpha: active
                    ? (contrast ? 0.46 : 0.3)
                    : (contrast ? 0.28 : 0.16),
              ),
              blurRadius: prominent ? (contrast ? 30 : 24) : (contrast ? 18 : 14),
              spreadRadius: contrast && prominent ? 2 : 1,
            ),
            if (contrast && prominent)
              BoxShadow(
                color: colors.accentPink.withValues(alpha: active ? 0.26 : 0.14),
                blurRadius: 24,
                spreadRadius: 1,
                offset: const Offset(2, 2),
              ),
          ]
        : const <BoxShadow>[];

    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        enabled: _enabled,
        label: tooltip,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          decoration: BoxDecoration(boxShadow: glow),
          child: TextButton(
            onPressed: onPressed,
            style: TextButton.styleFrom(
              minimumSize: Size.square(size),
              fixedSize: Size.square(size),
              padding: EdgeInsets.zero,
              backgroundColor: background,
              foregroundColor: iconColor,
              overlayColor: resolvedActive.withValues(alpha: 0.08),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.zero,
                side: BorderSide(
                  color: borderColor,
                  width: prominent ? 1.4 : 1,
                ),
              ),
              animationDuration: const Duration(milliseconds: 160),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Icon(
              icon,
              size: iconSize,
              color: iconColor,
              shadows: _enabled && (active || prominent)
                  ? <Shadow>[
                      Shadow(
                        color: resolvedActive.withValues(alpha: 0.7),
                        blurRadius: 10,
                      ),
                    ]
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}

/// Rectangular, textual button used outside the transport row.
class TerminalButton extends StatelessWidget {
  const TerminalButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.filled = false,
    this.accent,
    this.compact = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool filled;
  final Color? accent;

  /// Dense variant for inline player controls.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;
    final Color resolvedAccent = accent ?? colors.accentCyan;

    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: filled ? colors.onAccent : resolvedAccent,
        backgroundColor: filled ? resolvedAccent : Colors.transparent,
        disabledForegroundColor: colors.textSecondary,
        minimumSize: compact ? const Size(0, 30) : const Size(220, 44),
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 11 : 18,
          vertical: compact ? 6 : 12,
        ),
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
        side: BorderSide(
          color: onPressed == null
              ? colors.textPrimary.withValues(alpha: 0.08)
              : resolvedAccent.withValues(alpha: filled ? 0.95 : 0.48),
        ),
        textStyle: AppType.mono(
          size: compact ? 8.5 : 10,
          letterSpacing: compact ? 1 : 1.5,
        ),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      child: FittedBox(fit: BoxFit.scaleDown, child: Text(label)),
    );
  }
}
