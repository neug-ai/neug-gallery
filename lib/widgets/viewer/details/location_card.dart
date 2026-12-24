import 'package:aves/app_flavor.dart';
import 'package:aves/app_mode.dart';
import 'package:aves/model/entry/entry.dart';
import 'package:aves/model/source/collection_lens.dart';
import 'package:aves/widgets/common/extensions/build_context.dart';
import 'package:aves/widgets/common/identity/aves_filter_chip.dart';
import 'package:aves/widgets/viewer/action/entry_info_action_delegate.dart';
import 'package:aves/widgets/viewer/details/details_card.dart';
import 'package:aves/widgets/viewer/info/location_section.dart';
import 'package:aves_model/aves_model.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class const LocationCard({
  super.key,
  required final CollectionLens? collection,
  required final AvesEntry entry,
  required final EntryInfoActionDelegate actionDelegate,
  required final ValueNotifier<bool> isScrollingNotifier,
  required final ValueNotifier<EntryAction?> isEditingMetadataNotifier,
  required final AFilterCallback onFilterSelection,
}) extends StatefulWidget {
  @override
  State<LocationCard> createState() => _LocationCardState();
}

class _LocationCardState extends State<LocationCard> {
  @override
  void initState() {
    super.initState();
    _register(widget);
  }

  @override
  void didUpdateWidget(covariant LocationCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.entry != widget.entry) {
      _unregister(oldWidget);
      _register(widget);
    }
  }

  @override
  void dispose() {
    _unregister(widget);
    super.dispose();
  }

  void _register(LocationCard widget) => widget.entry.metadataChangeNotifier.addListener(_onMetadataChanged);

  void _unregister(LocationCard widget) => widget.entry.metadataChangeNotifier.removeListener(_onMetadataChanged);

  void _onMetadataChanged() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    const action = EntryAction.editLocation;
    final appMode = context.watch<ValueNotifier<AppMode>>().value;
    final actionVisible = widget.actionDelegate.isVisible(
      appMode: appMode,
      targetEntry: entry,
      action: action,
    );
    final canEdit = actionVisible && widget.actionDelegate.canApply(entry, action);
    final l10n = context.l10n;
    final modernGallery = context.read<AppFlavor>() == .china;
    final editButton = ValueListenableBuilder<EntryAction?>(
      valueListenable: widget.isEditingMetadataNotifier,
      builder: (context, editingAction, child) {
        final isEditing = editingAction != null;
        return FilledButton.tonalIcon(
          onPressed: !canEdit || isEditing
              ? null
              : () => widget.actionDelegate.onActionSelected(
                  context,
                  entry,
                  widget.collection,
                  action,
                ),
          icon: isEditing && editingAction == action
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Icon(entry.hasGps ? LucideIcons.pencil : LucideIcons.plus),
          label: Text(entry.hasGps ? l10n.viewerDetailsAdjustLocation : l10n.viewerDetailsAddLocation),
        );
      },
    );

    return DetailsCard(
      icon: LucideIcons.mapPin,
      title: l10n.viewerDetailsLocationTitle,
      trailing: modernGallery && actionVisible ? editButton : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (entry.hasGps)
            LocationSection(
              collection: widget.collection,
              entry: entry,
              showTitle: false,
              isScrollingNotifier: widget.isScrollingNotifier,
              onFilterSelection: widget.onFilterSelection,
            )
          else
            Text(
              l10n.viewerDetailsNoLocation,
              style: Theme.of(context).textTheme.bodyLarge?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          if (actionVisible && !modernGallery) ...[
            const SizedBox(height: 12),
            editButton,
          ],
          if (actionVisible && !canEdit) ...[
            const SizedBox(height: 8),
            Text(
              l10n.viewerDetailsLocationEditingUnavailable,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }
}
