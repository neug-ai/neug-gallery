import 'package:aves/model/entry/entry.dart';
import 'package:aves/model/explore/photo_labels.dart';
import 'package:aves/widgets/common/extensions/build_context.dart';
import 'package:aves/widgets/viewer/details/details_card.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

class const PhotoLabelsCard({super.key, required final AvesEntry entry}) extends StatefulWidget {
  @override
  State<PhotoLabelsCard> createState() => _PhotoLabelsCardState();
}

class _PhotoLabelsCardState extends State<PhotoLabelsCard> {
  static const _store = PhotoLabelsStore();
  late Future<PhotoLabels> _labels;

  @override
  void initState() {
    super.initState();
    _labels = _store.load(widget.entry);
  }

  @override
  void didUpdateWidget(covariant PhotoLabelsCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.entry != widget.entry) _labels = _store.load(widget.entry);
  }

  Future<void> _edit(PhotoLabels current) async {
    final photo = widget.entry;
    final l10n = context.l10n;
    var tagsText = current.tags.join('、');
    var descriptionText = current.description;
    String? errorText;
    final updated = await showDialog<PhotoLabels>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(l10n.viewerDetailsLabelsEdit),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextFormField(
                  initialValue: tagsText,
                  onChanged: (value) => tagsText = value,
                  decoration: InputDecoration(labelText: l10n.searchTagsSectionTitle, hintText: l10n.viewerDetailsLabelsTagHint),
                  maxLines: 2,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  initialValue: descriptionText,
                  onChanged: (value) => descriptionText = value,
                  decoration: InputDecoration(labelText: l10n.viewerInfoLabelDescription, hintText: l10n.viewerDetailsLabelsDescriptionHint),
                  minLines: 2,
                  maxLines: 4,
                ),
                if (errorText != null) ...[
                  const SizedBox(height: 8),
                  Text(errorText!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.cancelTooltip)),
            FilledButton(
              onPressed: () {
                final tags = PhotoLabels.parseTags(tagsText);
                final description = descriptionText.trim();
                try {
                  PhotoLabels.validate(tags, description);
                  Navigator.pop(context, PhotoLabels(tags, description));
                } on FormatException catch (error) {
                  setDialogState(() => errorText = error.message == 'tag' ? l10n.viewerDetailsLabelsTagTooLong : l10n.viewerDetailsLabelsDescriptionTooLong);
                }
              },
              child: Text(l10n.saveTooltip),
            ),
          ],
        ),
      ),
    );
    if (updated == null || !mounted || widget.entry != photo) return;
    try {
      await _store.save(photo, updated);
      if (!mounted) return;
      if (widget.entry == photo) {
        setState(() {
          _labels = _store.load(photo);
        });
      }
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.viewerDetailsLabelsSaved)));
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${l10n.viewerDetailsLabelsSaveError}: $error')));
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<PhotoLabels>(
    future: _labels,
    builder: (context, snapshot) {
      final labels = snapshot.data;
      final l10n = context.l10n;
      final colors = Theme.of(context).colorScheme;
      final textTheme = Theme.of(context).textTheme;
      return DetailsCard(
        icon: LucideIcons.tag,
        title: l10n.viewerDetailsLabelsTitle,
        trailing: IconButton(
          tooltip: l10n.viewerDetailsLabelsEdit,
          onPressed: labels == null ? null : () => _edit(labels),
          icon: const Icon(LucideIcons.pencil, size: 19),
          style: IconButton.styleFrom(backgroundColor: colors.surfaceContainerHigh.withValues(alpha: .7)),
        ),
        child: snapshot.hasError
            ? Text(l10n.viewerDetailsLabelsLoadError)
            : labels == null
            ? Text(l10n.viewerDetailsLabelsLoading)
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l10n.searchTagsSectionTitle, style: textTheme.labelMedium?.copyWith(color: colors.onSurfaceVariant)),
                  const SizedBox(height: 8),
                  labels.tags.isEmpty
                      ? Text(l10n.tagEmpty, style: textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant))
                      : Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final tag in labels.tags)
                              DecoratedBox(
                                decoration: BoxDecoration(color: colors.surfaceContainerHigh, borderRadius: BorderRadius.circular(16)),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                                  child: Text(tag, style: textTheme.labelMedium),
                                ),
                              ),
                          ],
                        ),
                  const SizedBox(height: 16),
                  Text(l10n.viewerInfoLabelDescription, style: textTheme.labelMedium?.copyWith(color: colors.onSurfaceVariant)),
                  const SizedBox(height: 6),
                  Text(labels.description.isEmpty ? l10n.viewerDetailsLabelsNoDescription : labels.description, style: textTheme.bodyMedium?.copyWith(color: labels.description.isEmpty ? colors.onSurfaceVariant : colors.onSurface)),
                  const SizedBox(height: 10),
                  Text(l10n.viewerDetailsLabelsLocalOnly, style: textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
                ],
              ),
      );
    },
  );
}
