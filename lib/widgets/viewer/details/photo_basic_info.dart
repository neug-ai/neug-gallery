import 'package:aves/app_flavor.dart';
import 'package:aves/app_mode.dart';
import 'package:aves/model/entry/entry.dart';
import 'package:aves/model/settings/settings.dart';
import 'package:aves/model/source/collection_lens.dart';
import 'package:aves/theme/format.dart';
import 'package:aves/widgets/common/extensions/build_context.dart';
import 'package:aves/widgets/viewer/action/entry_info_action_delegate.dart';
import 'package:aves_model/aves_model.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class PhotoBasicInfo extends StatefulWidget {
  final CollectionLens? collection;
  final AvesEntry entry;
  final EntryInfoActionDelegate actionDelegate;
  final ValueNotifier<EntryAction?> isEditingMetadataNotifier;

  const new({
    super.key,
    required this.collection,
    required this.entry,
    required this.actionDelegate,
    required this.isEditingMetadataNotifier,
  });

  @override
  State<PhotoBasicInfo> createState() => _PhotoBasicInfoState();
}

class _PhotoBasicInfoState extends State<PhotoBasicInfo> {
  @override
  void initState() {
    super.initState();
    _register(widget);
  }

  @override
  void didUpdateWidget(covariant PhotoBasicInfo oldWidget) {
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

  void _register(PhotoBasicInfo widget) => widget.entry.metadataChangeNotifier.addListener(_onMetadataChanged);

  void _unregister(PhotoBasicInfo widget) => widget.entry.metadataChangeNotifier.removeListener(_onMetadataChanged);

  void _onMetadataChanged() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final entry = widget.entry;
    final date = entry.bestDate;
    final use24hour = MediaQuery.alwaysUse24HourFormatOf(context);
    final dateText = date != null ? formatDay(date, settings.avesLocale) : context.l10n.viewerInfoUnknown;
    final timeText = date != null ? formatTime(date, settings.avesLocale, use24hour) : null;
    const action = EntryAction.editDate;
    final appMode = context.watch<ValueNotifier<AppMode>>().value;
    final actionVisible = widget.actionDelegate.isVisible(
      appMode: appMode,
      targetEntry: entry,
      action: action,
    );
    final canEdit = actionVisible && widget.actionDelegate.canApply(entry, action);
    final modernGallery = context.read<AppFlavor>() == .china;

    Widget editButton({bool compact = false}) => ValueListenableBuilder<EntryAction?>(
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
              : const Icon(LucideIcons.calendarDays),
          label: Text(compact ? context.l10n.viewerDetailsAdjustDateTime : context.l10n.entryInfoActionEditDate),
        );
      },
    );

    if (modernGallery) {
      return Semantics(
        header: true,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          dateText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                            letterSpacing: -.2,
                          ),
                        ),
                        if (timeText != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            timeText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (actionVisible) ...[
                    const SizedBox(width: 10),
                    editButton(compact: true),
                  ],
                ],
              ),
            ],
          ),
        ),
      );
    }

    final title = entry.bestTitle;
    return Semantics(
      header: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              date != null ? formatDateTime(date, settings.avesLocale, use24hour) : context.l10n.viewerInfoUnknown,
              style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w600),
            ),
            if (title != null && title.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyLarge?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ],
            if (actionVisible) ...[
              const SizedBox(height: 12),
              editButton(),
            ],
          ],
        ),
      ),
    );
  }
}
