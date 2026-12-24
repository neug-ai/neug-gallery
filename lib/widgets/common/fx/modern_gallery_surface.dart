import 'package:aves/model/settings/settings.dart';
import 'package:aves/widgets/common/fx/blurred.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';

/// A restrained translucent surface used by the China gallery presentation.
///
/// It deliberately owns no gestures or animation so existing action delegates
/// and viewer behaviour remain unchanged.
class ModernGallerySurface extends StatelessWidget {
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry padding;
  final bool enableBlur;
  final bool onImage;
  final bool denseGlass;
  final bool floatingGlass;
  final bool viewerChrome;
  final bool liquidGlass;
  final double glassOpacityFactor;
  final Widget child;

  static const _imageBlur = ImageFilterConfig.blur(sigmaX: 7, sigmaY: 7);

  const new({
    super.key,
    this.borderRadius = const BorderRadius.all(Radius.circular(28)),
    this.padding = EdgeInsets.zero,
    this.enableBlur = true,
    this.onImage = false,
    this.denseGlass = false,
    this.floatingGlass = false,
    this.viewerChrome = false,
    this.liquidGlass = false,
    this.glassOpacityFactor = 1,
    required this.child,
  }) : assert(glassOpacityFactor >= 0 && glassOpacityFactor <= 1);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    // Keep image chrome translucent on devices where general blur is disabled.
    final blurred = enableBlur && (onImage || settings.enableBlurEffect);
    final background = isDark ? const Color(0xFF252A31) : const Color(0xFFFCFDFE);
    final imageGlassColors = viewerChrome
        ? isDark
              ? const [Color(0xA63F4B55), Color(0x8C303C47), Color(0x9936404A)]
              : const [Color(0xDBFFFFFF), Color(0xA8FFFFFF), Color(0xBFFFFFFF)]
        : denseGlass
        ? isDark
              ? const [Color(0xD9404B55), Color(0xB82B3640), Color(0xC235404A)]
              : const [Color(0xE8FFFFFF), Color(0xC2FFFFFF), Color(0xD6FFFFFF)]
        : isDark
        ? const [Color(0xB8404B55), Color(0x912B3640), Color(0xA235404A)]
        : const [Color(0xD6FFFFFF), Color(0xA3FFFFFF), Color(0xBFFFFFFF)];
    final glassGradient = floatingGlass
        ? const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xE8FFFFFF), Color(0xD6FFFFFF), Color(0xE2FFFFFF)],
            stops: [0, .55, 1],
          )
        : onImage
        ? LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: glassOpacityFactor == 1 ? imageGlassColors : imageGlassColors.map((color) => color.withValues(alpha: color.a * glassOpacityFactor)).toList(growable: false),
            stops: const [0, .55, 1],
          )
        : null;
    final borderColor = floatingGlass
        ? Colors.white.withValues(alpha: .82)
        : viewerChrome
        ? Colors.white.withValues(alpha: isDark ? .12 : .38)
        : onImage
        ? Colors.white.withValues(alpha: isDark ? .23 : .72)
        : isDark
        ? Colors.white.withValues(alpha: .10)
        : const Color(0xFFE4E9EE);
    final foreground = floatingGlass
        ? const Color(0xFF171D23)
        : isDark
        ? Colors.white
        : const Color(0xFF171D23);
    final contentTheme = onImage || floatingGlass
        ? theme.copyWith(
            colorScheme: theme.colorScheme.copyWith(
              primary: foreground,
              onSurface: foreground,
              onSurfaceVariant: floatingGlass
                  ? const Color(0xFF505B66)
                  : isDark
                  ? const Color(0xFFD3D9DF)
                  : const Color(0xFF5E6974),
            ),
            textTheme: theme.textTheme.apply(bodyColor: foreground, displayColor: foreground),
            iconTheme: theme.iconTheme.copyWith(color: foreground),
            splashColor: foreground.withValues(alpha: .14),
            highlightColor: foreground.withValues(alpha: .08),
          )
        : theme;
    if (liquidGlass) {
      return GlassContainer(
        shape: LiquidRoundedRectangle(borderRadius: borderRadius.topLeft.x),
        settings: viewerChrome
            ? (isDark ? LiquidGlassSettings.ios27Dark : LiquidGlassSettings.ios27Light)
            : const LiquidGlassSettings(blur: 4, thickness: 28, chromaticAberration: .02),
        quality: GlassQuality.premium,
        useOwnLayer: true,
        clipBehavior: Clip.antiAlias,
        padding: padding,
        child: Theme(data: contentTheme, child: Material(type: MaterialType.transparency, child: child)),
      );
    }
    final glass = DecoratedBox(
      decoration: BoxDecoration(
        color: floatingGlass
            ? null
            : onImage
            ? null
            : background,
        gradient: glassGradient,
        border: Border.all(color: borderColor, width: .8),
        borderRadius: borderRadius,
      ),
      child: Theme(
        data: contentTheme,
        child: Material(
          type: MaterialType.transparency,
          child: Padding(
            padding: padding,
            child: child,
          ),
        ),
      ),
    );
    final highlightedGlass = onImage
        ? DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: borderRadius,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: isDark
                    ? const [Color(0xB3FFFFFF), Color(0x1AFFFFFF), Color(0x66FFFFFF)]
                    : const [Color(0xFFFFFFFF), Color(0x40FFFFFF), Color(0xB3FFFFFF)],
              ),
            ),
            child: Padding(padding: const EdgeInsets.all(1), child: glass),
          )
        : glass;

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(
              alpha: viewerChrome
                  ? isDark
                        ? .14
                        : .07
                  : floatingGlass
                  ? .10
                  : onImage
                  ? isDark
                        ? .28
                        : .10
                  : isDark
                  ? .20
                  : .07,
            ),
            blurRadius: onImage ? 24 : 14,
            offset: onImage ? const Offset(0, 8) : const Offset(0, 4),
          ),
        ],
      ),
      child: enableBlur
          ? BlurredRRect(
              enabled: blurred,
              borderRadius: borderRadius,
              filterConfig: onImage ? _imageBlur : null,
              child: highlightedGlass,
            )
          : ClipRRect(
              borderRadius: borderRadius,
              child: highlightedGlass,
            ),
    );
  }
}
