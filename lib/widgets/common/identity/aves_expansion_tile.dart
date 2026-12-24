import 'package:aves/theme/durations.dart';
import 'package:aves/theme/themes.dart';
import 'package:aves/widgets/common/identity/highlight_title.dart';
import 'package:expansion_tile_card/expansion_tile_card.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class AvesExpansionTile extends StatelessWidget {
  final String value;
  final Widget? leading;
  final String title;
  final Color? highlightColor;
  final ValueNotifier<String?>? expandedNotifier;
  final bool initiallyExpanded, showHighlight, modern;
  final List<Widget> children;

  const new({
    super.key,
    String? value,
    this.leading,
    required this.title,
    this.highlightColor,
    this.expandedNotifier,
    this.initiallyExpanded = false,
    this.showHighlight = true,
    this.modern = false,
    required this.children,
  }) : value = value ?? title;

  @override
  Widget build(BuildContext context) {
    final enabled = children.isNotEmpty == true;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    Widget titleChild = modern
        ? Text(
            title,
            style: theme.textTheme.titleMedium?.copyWith(
              color: enabled ? colorScheme.onSurface : colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          )
        : HighlightTitle(
            title: title,
            color: highlightColor,
            enabled: enabled,
            showHighlight: showHighlight,
          );
    if (leading != null) {
      titleChild = Row(
        children: [
          leading!,
          const SizedBox(width: 8),
          Expanded(child: titleChild),
        ],
      );
    }

    final animationDuration = context.select<DurationsData, Duration>((v) => v.expansionTileAnimation);
    final borderRadius = BorderRadius.circular(modern ? 24 : 8);
    final tile = ExpansionTileCard(
      // key is expected by test driver
      key: Key('tilecard-$value'),
      value: value,
      expandedNotifier: expandedNotifier,
      title: titleChild,
      expandable: enabled,
      initiallyExpanded: initiallyExpanded,
      initialPadding: EdgeInsets.zero,
      finalPadding: modern ? EdgeInsets.zero : const EdgeInsets.symmetric(vertical: 6.0),
      contentPadding: modern ? const EdgeInsets.symmetric(horizontal: 20, vertical: 4) : null,
      borderRadius: borderRadius,
      elevation: modern ? 0 : 2,
      initialElevation: 0,
      baseColor: modern ? colorScheme.surfaceContainerLow : Themes.firstLayerColor(context),
      expandedColor: modern ? colorScheme.surfaceContainerLow : null,
      expandedTextColor: colorScheme.onSurface,
      duration: animationDuration,
      shadowColor: modern ? Colors.transparent : theme.shadowColor,
      trailing: modern
          ? Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 24,
              color: colorScheme.onSurfaceVariant,
            )
          : null,
      animateTrailing: modern,
      child: Column(
        crossAxisAlignment: .start,
        children: [
          if (!modern) ...[
            const Divider(thickness: 1, height: 1),
            const SizedBox(height: 4),
          ],
          if (enabled) ...children,
        ],
      ),
    );

    if (!modern) return tile;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          border: Border.all(
            color: colorScheme.outlineVariant.withValues(alpha: .42),
            width: .8,
          ),
          borderRadius: borderRadius,
        ),
        child: ClipRRect(
          borderRadius: borderRadius,
          child: tile,
        ),
      ),
    );
  }
}
