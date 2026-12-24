import 'package:aves/widgets/common/extensions/build_context.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

class const MetadataEntryButton({
  super.key,
  required final VoidCallback onPressed,
  final bool embedded = false,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final tile = ListTile(
      contentPadding: embedded ? const EdgeInsets.symmetric(horizontal: 20, vertical: 3) : null,
      leading: const Icon(LucideIcons.info),
      title: Text(context.l10n.viewerDetailsFullMetadata),
      trailing: const Icon(LucideIcons.chevronRight),
      onTap: onPressed,
    );
    if (embedded) return tile;

    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(24)),
      ),
      child: tile,
    );
  }
}
