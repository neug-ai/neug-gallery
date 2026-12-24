import 'package:aves/app_flavor.dart';
import 'package:aves/model/entry/entry.dart';
import 'package:aves/model/entry/extensions/props.dart';
import 'package:aves/model/source/collection_lens.dart';
import 'package:aves/widgets/common/extensions/build_context.dart';
import 'package:aves/widgets/common/identity/aves_filter_chip.dart';
import 'package:aves/widgets/common/map/decorator.dart';
import 'package:aves/widgets/common/providers/map_theme_provider.dart';
import 'package:aves/widgets/viewer/action/entry_info_action_delegate.dart';
import 'package:aves/widgets/viewer/details/camera_info_card.dart';
import 'package:aves/widgets/viewer/details/details_card.dart';
import 'package:aves/widgets/viewer/details/file_info_card.dart';
import 'package:aves/widgets/viewer/details/location_card.dart';
import 'package:aves/widgets/viewer/details/metadata_entry_button.dart';
import 'package:aves/widgets/viewer/details/photo_basic_info.dart';
import 'package:aves/widgets/viewer/details/photo_labels_card.dart';
import 'package:aves/widgets/viewer/details/privacy_metadata_button.dart';
import 'package:aves_map/aves_map.dart';
import 'package:aves_model/aves_model.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// Compact, lazily built viewer details presented by the existing vertical
/// viewer pager. The pager provides the sheet gesture while this widget owns
/// the modern information hierarchy.
class const PhotoDetailsSheet({
  super.key,
  required final CollectionLens? collection,
  required final AvesEntry entry,
  required final EntryInfoActionDelegate actionDelegate,
  required final ValueNotifier<bool> isScrollingNotifier,
  required final ValueNotifier<EntryAction?> isEditingMetadataNotifier,
  required final AFilterCallback onFilterSelection,
  required final VoidCallback onOpenFullMetadata,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final modernGallery = context.read<AppFlavor>() == .china;
    return SliverList(
      delegate: SliverChildBuilderDelegate(
        (context, index) {
          final detailIndex = modernGallery && index > 2 ? index - 1 : index;
          final child = modernGallery && index == 2
              ? entry.isVideo
                    ? const SizedBox()
                    : _DeferredUntilIdle(
                        resetKey: entry,
                        isScrollingNotifier: isScrollingNotifier,
                        builder: (context) => PhotoLabelsCard(entry: entry),
                      )
              : switch (detailIndex) {
                  0 => const _SheetHandle(),
                  1 => PhotoBasicInfo(
                    collection: collection,
                    entry: entry,
                    actionDelegate: actionDelegate,
                    isEditingMetadataNotifier: isEditingMetadataNotifier,
                  ),
                  2 => _DeferredUntilIdle(
                    resetKey: entry,
                    isScrollingNotifier: isScrollingNotifier,
                    placeholderBuilder: modernGallery ? (context) => const CameraInfoPlaceholderCard() : null,
                    builder: (context) => CameraInfoCard(entry: entry),
                  ),
                  3 =>
                    entry.hasGps
                        ? _DeferredUntilIdle(
                            resetKey: entry,
                            isScrollingNotifier: isScrollingNotifier,
                            placeholderBuilder: modernGallery ? _buildLocationPlaceholder : null,
                            builder: (context) => LocationCard(
                              collection: collection,
                              entry: entry,
                              actionDelegate: actionDelegate,
                              isScrollingNotifier: isScrollingNotifier,
                              isEditingMetadataNotifier: isEditingMetadataNotifier,
                              onFilterSelection: onFilterSelection,
                            ),
                          )
                        : LocationCard(
                            collection: collection,
                            entry: entry,
                            actionDelegate: actionDelegate,
                            isScrollingNotifier: isScrollingNotifier,
                            isEditingMetadataNotifier: isEditingMetadataNotifier,
                            onFilterSelection: onFilterSelection,
                          ),
                  4 => FileInfoCard(entry: entry),
                  5 =>
                    modernGallery
                        ? Column(
                            children: [
                              Divider(height: 1, thickness: 1, indent: 20, endIndent: 20, color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: .45)),
                              MetadataEntryButton(
                                embedded: true,
                                onPressed: onOpenFullMetadata,
                              ),
                              const Divider(height: 1, indent: 20, endIndent: 20),
                              PrivacyMetadataButton(
                                embedded: true,
                                entry: entry,
                                actionDelegate: actionDelegate,
                              ),
                              const SizedBox(height: 20),
                            ],
                          )
                        : MetadataEntryButton(onPressed: onOpenFullMetadata),
                  6 =>
                    modernGallery
                        ? const SizedBox()
                        : PrivacyMetadataButton(
                            entry: entry,
                            actionDelegate: actionDelegate,
                          ),
                  _ => const SizedBox(),
                };
          return Padding(
            padding: index == 0 || modernGallery ? EdgeInsets.zero : const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: child,
          );
        },
        childCount: 7,
        addAutomaticKeepAlives: true,
      ),
    );
  }

  Widget _buildLocationPlaceholder(BuildContext context) => const _LocationCardPlaceholder();
}

class _DeferredUntilIdle extends StatefulWidget {
  final Object resetKey;
  final ValueNotifier<bool> isScrollingNotifier;
  final WidgetBuilder? placeholderBuilder;
  final WidgetBuilder builder;

  const new({
    required this.resetKey,
    required this.isScrollingNotifier,
    this.placeholderBuilder,
    required this.builder,
  });

  @override
  State<_DeferredUntilIdle> createState() => _DeferredUntilIdleState();
}

class _DeferredUntilIdleState extends State<_DeferredUntilIdle> {
  late bool _loaded;

  @override
  void initState() {
    super.initState();
    _loaded = !widget.isScrollingNotifier.value;
    widget.isScrollingNotifier.addListener(_onScrollingChanged);
  }

  @override
  void didUpdateWidget(covariant _DeferredUntilIdle oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isScrollingNotifier != widget.isScrollingNotifier) {
      oldWidget.isScrollingNotifier.removeListener(_onScrollingChanged);
      widget.isScrollingNotifier.addListener(_onScrollingChanged);
    }
    if (oldWidget.resetKey != widget.resetKey) {
      _loaded = !widget.isScrollingNotifier.value;
    }
  }

  @override
  void dispose() {
    widget.isScrollingNotifier.removeListener(_onScrollingChanged);
    super.dispose();
  }

  void _onScrollingChanged() {
    if (!_loaded && !widget.isScrollingNotifier.value) {
      setState(() => _loaded = true);
    }
  }

  @override
  Widget build(BuildContext context) => _loaded ? widget.builder(context) : widget.placeholderBuilder?.call(context) ?? const SizedBox();
}

class const _LocationCardPlaceholder() extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.surfaceContainerHighest;
    Widget bar(double width, double height, {double radius = 8}) {
      return Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.all(Radius.circular(radius)),
        ),
      );
    }

    return ExcludeSemantics(
      child: DetailsCard(
        icon: LucideIcons.mapPin,
        title: context.l10n.viewerDetailsLocationTitle,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(
              height: 200,
              child: MapTheme(
                interactive: false,
                showCoordinateFilter: false,
                navigationButton: MapNavigationButton.none,
                visualDensity: VisualDensity.compact,
                child: MapDecorator(child: SizedBox.expand()),
              ),
            ),
            const SizedBox(height: 14),
            bar(156, 13),
            const SizedBox(height: 10),
            bar(double.infinity, 13),
            const SizedBox(height: 14),
            bar(136, 40, radius: 20),
          ],
        ),
      ),
    );
  }
}

class const _SheetHandle() extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant.withValues(alpha: .35);
    return Center(
      child: Padding(
        padding: const EdgeInsets.only(top: 10, bottom: 4),
        child: Container(
          width: 36,
          height: 4,
          decoration: BoxDecoration(
            color: color,
            borderRadius: const BorderRadius.all(Radius.circular(2)),
          ),
        ),
      ),
    );
  }
}
