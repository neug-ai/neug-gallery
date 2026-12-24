import 'package:aves/model/entry/entry.dart';
import 'package:aves/widgets/common/extensions/build_context.dart';
import 'package:aves/widgets/viewer/action/entry_info_action_delegate.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

class PrivacyMetadataButton extends StatefulWidget {
  final AvesEntry entry;
  final EntryInfoActionDelegate actionDelegate;
  final bool embedded;

  const new({
    super.key,
    required this.entry,
    required this.actionDelegate,
    this.embedded = false,
  });

  @override
  State<PrivacyMetadataButton> createState() => _PrivacyMetadataButtonState();
}

class _PrivacyMetadataButtonState extends State<PrivacyMetadataButton> {
  bool _isWorking = false;

  @override
  Widget build(BuildContext context) {
    final canCreate = widget.actionDelegate.canCreatePrivacyCopy(widget.entry);
    final tile = ListTile(
      contentPadding: widget.embedded ? const EdgeInsets.symmetric(horizontal: 20, vertical: 4) : null,
      leading: const Icon(LucideIcons.shieldCheck),
      title: Text(context.l10n.viewerDetailsPrivacyCopy),
      subtitle: Text(context.l10n.viewerDetailsPrivacyCopyDescription),
      trailing: _isWorking
          ? const SizedBox.square(
              dimension: 22,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(LucideIcons.copy),
      enabled: canCreate && !_isWorking,
      onTap: canCreate && !_isWorking ? _createPrivacyCopy : null,
    );
    if (widget.embedded) return tile;

    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: Theme.of(context).colorScheme.errorContainer.withValues(alpha: .45),
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(24)),
      ),
      child: tile,
    );
  }

  Future<void> _createPrivacyCopy() async {
    setState(() => _isWorking = true);
    try {
      await widget.actionDelegate.createPrivacyCopy(context, widget.entry);
    } finally {
      if (mounted) setState(() => _isWorking = false);
    }
  }
}
