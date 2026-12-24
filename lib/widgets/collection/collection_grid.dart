import 'dart:async';

import 'package:aves/app_flavor.dart';
import 'package:aves/app_mode.dart';
import 'package:aves/model/app/permissions.dart';
import 'package:aves/model/entry/entry.dart';
import 'package:aves/model/favourites.dart';
import 'package:aves/model/filters/favourite.dart';
import 'package:aves/model/filters/mime.dart';
import 'package:aves/model/filters/trash.dart';
import 'package:aves/model/selection.dart';
import 'package:aves/model/settings/settings.dart';
import 'package:aves/model/source/collection_lens.dart';
import 'package:aves/model/source/collection_source.dart';
import 'package:aves/model/source/section_keys.dart';
import 'package:aves/ref/mime_types.dart';
import 'package:aves/theme/durations.dart';
import 'package:aves/theme/icons.dart';
import 'package:aves/locale/calendar/calendar_utils.dart';
import 'package:aves/utils/time_utils.dart';
import 'package:aves/widgets/collection/app_bar.dart';
import 'package:aves/widgets/collection/draggable_thumb_label.dart';
import 'package:aves/widgets/collection/grid/list_details_theme.dart';
import 'package:aves/widgets/collection/grid/section_layout.dart';
import 'package:aves/widgets/collection/grid/tile.dart';
import 'package:aves/widgets/collection/loading.dart';
import 'package:aves/widgets/common/basic/draggable_scrollbar/scrollbar.dart';
import 'package:aves/widgets/common/basic/insets.dart';
import 'package:aves/widgets/common/behaviour/routes.dart';
import 'package:aves/widgets/common/behaviour/sloppy_scroll_physics.dart';
import 'package:aves/widgets/common/extensions/build_context.dart';
import 'package:aves/widgets/common/extensions/media_query.dart';
import 'package:aves/widgets/common/fx/modern_gallery_surface.dart';
import 'package:aves/widgets/common/grid/draggable_thumb_label.dart';
import 'package:aves/widgets/common/grid/item_tracker.dart';
import 'package:aves/widgets/common/grid/scaling.dart';
import 'package:aves/widgets/common/grid/sections/fixed/scale_grid.dart';
import 'package:aves/widgets/common/grid/sections/list_layout.dart';
import 'package:aves/widgets/common/grid/sections/section_layout.dart';
import 'package:aves/widgets/common/grid/selector.dart';
import 'package:aves/widgets/common/grid/sliver.dart';
import 'package:aves/widgets/common/grid/theme.dart';
import 'package:aves/widgets/common/identity/buttons/outlined_button.dart';
import 'package:aves/widgets/common/identity/empty.dart';
import 'package:aves/widgets/common/identity/scroll_thumb.dart';
import 'package:aves/widgets/common/providers/tile_extent_controller_provider.dart';
import 'package:aves/widgets/common/providers/viewer_entry_provider.dart';
import 'package:aves/widgets/common/thumbnail/decorated.dart';
import 'package:aves/widgets/common/thumbnail/image.dart';
import 'package:aves/widgets/common/thumbnail/notifications.dart';
import 'package:aves/widgets/common/tile_extent_controller.dart';
import 'package:aves/widgets/navigation/nav_bar/nav_bar.dart';
import 'package:aves/widgets/viewer/entry_viewer_page.dart';
import 'package:aves_model/aves_model.dart';
import 'package:collection/collection.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_staggered_animations/flutter_staggered_animations.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';

class OpenChinaTrashNotification extends Notification;

class CollectionGrid extends StatefulWidget {
  final String settingsRouteKey;

  static const double extentMin = 46;
  static const double extentMax = 300;
  static const double fixedExtentLayoutSpacing = 2;
  static const double mosaicLayoutSpacing = 4;

  static int get columnCountDefault => settings.useTvLayout ? 6 : 4;

  const new({
    super.key,
    required this.settingsRouteKey,
  });

  @override
  State<CollectionGrid> createState() => _CollectionGridState();
}

class _CollectionGridState extends State<CollectionGrid> {
  TileExtentController? _tileExtentController;

  String get settingsRouteKey => widget.settingsRouteKey;

  @override
  void dispose() {
    _tileExtentController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final spacing = context.select<Settings, double>((v) => v.getTileLayout(settingsRouteKey) == TileLayout.mosaic ? CollectionGrid.mosaicLayoutSpacing : CollectionGrid.fixedExtentLayoutSpacing);
    if (_tileExtentController?.spacing != spacing) {
      _tileExtentController = TileExtentController(
        settingsRouteKey: settingsRouteKey,
        columnCountDefault: CollectionGrid.columnCountDefault,
        extentMin: CollectionGrid.extentMin,
        extentMax: CollectionGrid.extentMax,
        spacing: spacing,
        horizontalPadding: 2,
      );
    }
    return TileExtentControllerProvider(
      controller: _tileExtentController!,
      child: const _CollectionGridContent(),
    );
  }
}

class _CollectionGridContent extends StatefulWidget {
  const new();

  @override
  State<_CollectionGridContent> createState() => _CollectionGridContentState();
}

class _CollectionGridContentState extends State<_CollectionGridContent> {
  final ValueNotifier<AvesEntry?> _focusedItemNotifier = ValueNotifier(null);
  final ValueNotifier<bool> _isScrollingNotifier = ValueNotifier(false);
  final ValueNotifier<AppMode> _selectingAppModeNotifier = ValueNotifier(.pickFilteredMediaInternal);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => context.read<ViewerEntryNotifier>().value = null);
  }

  @override
  void dispose() {
    _focusedItemNotifier.dispose();
    _isScrollingNotifier.dispose();
    _selectingAppModeNotifier.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final chinaTrash = context.read<AppFlavor>() == .china && context.read<CollectionLens>().filters.contains(TrashFilter.instance);
    final selectable = !chinaTrash && context.select<ValueNotifier<AppMode>, bool>((v) => v.value.canSelectMedia);
    final settingsRouteKey = context.read<TileExtentController>().settingsRouteKey;
    final tileLayout = context.select<Settings, TileLayout>((v) => v.getTileLayout(settingsRouteKey));
    return Consumer<CollectionLens>(
      builder: (context, collection, child) {
        final sectionedListLayoutProvider = ValueListenableBuilder<double>(
          valueListenable: context.select<TileExtentController, ValueNotifier<double>>((controller) => controller.extentNotifier),
          builder: (context, thumbnailExtent, child) {
            assert(thumbnailExtent > 0);
            return Selector<TileExtentController, (double, int, double, double)>(
              selector: (context, c) => (c.viewportSize.width, c.columnCount, c.spacing, c.horizontalPadding),
              builder: (context, c, child) {
                final (scrollableWidth, columnCount, tileSpacing, horizontalPadding) = c;
                final source = collection.source;
                return GridTheme(
                  extent: thumbnailExtent,
                  child: EntryListDetailsTheme(
                    extent: thumbnailExtent,
                    child: ValueListenableBuilder<SourceState>(
                      valueListenable: source.stateNotifier,
                      builder: (context, sourceState, child) {
                        late final Duration tileAnimationDelay;
                        if (sourceState == SourceState.ready) {
                          // do not listen for animation delay change
                          final target = context.read<DurationsData>().staggeredAnimationPageTarget;
                          tileAnimationDelay = context.read<TileExtentController>().getTileAnimationDelay(target);
                        } else {
                          tileAnimationDelay = Duration.zero;
                        }

                        return NotificationListener<OpenViewerNotification>(
                          onNotification: (notification) {
                            _goToViewer(collection, notification.entry);
                            return true;
                          },
                          child: StreamBuilder<AspectRatioChangedEvent>(
                            stream: source.eventBus.on<AspectRatioChangedEvent>(),
                            builder: (context, _) => SectionedEntryListLayoutProvider(
                              collection: collection,
                              selectable: selectable,
                              scrollableWidth: scrollableWidth,
                              tileLayout: tileLayout,
                              columnCount: columnCount,
                              spacing: tileSpacing,
                              horizontalPadding: horizontalPadding,
                              tileExtent: thumbnailExtent,
                              tileBuilder: (entry, tileSize) {
                                final extent = tileSize.shortestSide;
                                return ListenableBuilder(
                                  listenable: favourites,
                                  builder: (context, child) {
                                    Widget tile = InteractiveTile(
                                      key: ValueKey(entry.id),
                                      collection: collection,
                                      entry: entry,
                                      thumbnailExtent: extent,
                                      tileLayout: tileLayout,
                                      isScrollingNotifier: _isScrollingNotifier,
                                    );
                                    if (!settings.useTvLayout) return tile;

                                    return Focus(
                                      onFocusChange: (focused) {
                                        if (focused) {
                                          _focusedItemNotifier.value = entry;
                                        } else if (_focusedItemNotifier.value == entry) {
                                          _focusedItemNotifier.value = null;
                                        }
                                      },
                                      child: ValueListenableBuilder<AvesEntry?>(
                                        valueListenable: _focusedItemNotifier,
                                        builder: (context, focusedItem, child) {
                                          return AnimatedScale(
                                            scale: focusedItem == entry ? 1 : .9,
                                            curve: Curves.fastOutSlowIn,
                                            duration: context.select<DurationsData, Duration>((v) => v.tvImageFocusAnimation),
                                            child: child!,
                                          );
                                        },
                                        child: tile,
                                      ),
                                    );
                                  },
                                );
                              },
                              tileAnimationDelay: tileAnimationDelay,
                              child: child!,
                            ),
                          ),
                        );
                      },
                      child: child,
                    ),
                  ),
                );
              },
              child: child,
            );
          },
          child: _CollectionSectionedContent(
            collection: collection,
            isScrollingNotifier: _isScrollingNotifier,
            scrollController: PrimaryScrollController.of(context),
            tileLayout: tileLayout,
            selectable: selectable,
          ),
        );
        return sectionedListLayoutProvider;
      },
    );
  }

  Future<void> _goToViewer(CollectionLens collection, AvesEntry entry) async {
    final isChinaFlavor = context.read<AppFlavor>() == .china;
    final animate = context.read<Settings>().animate;
    const chinaViewerOpenDuration = Duration(milliseconds: 220);
    const chinaViewerCloseDuration = Duration(milliseconds: 200);

    // track viewer entry for dynamic hero placeholder
    final viewerEntryNotifier = context.read<ViewerEntryNotifier>();

    // prevent navigating again to the same entry until fully back,
    // as a workaround for the hero pop/push diversion animation issue
    // (cf `ThumbnailImage` `Hero` usage)
    if (viewerEntryNotifier.value == entry) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => viewerEntryNotifier.value = entry);

    final viewerCollection = collection.copyWith(
      listenToSource: false,
    );
    final selection = context.read<Selection<AvesEntry>>();
    final route = TransparentMaterialPageRoute<void>(
      settings: const RouteSettings(name: EntryViewerPage.routeName),
      transitionDuration: isChinaFlavor ? (animate ? chinaViewerOpenDuration : Duration.zero) : ADurations.pageTransitionExact,
      reverseTransitionDuration: isChinaFlavor ? (animate ? chinaViewerCloseDuration : Duration.zero) : ADurations.pageTransitionExact,
      useDirectTransitions: isChinaFlavor,
      pageBuilder: (context, a, sa) {
        Widget child = EntryViewerPage(
          collection: viewerCollection,
          initialEntry: entry,
        );

        if (selection.isSelecting) {
          child = MultiProvider(
            providers: [
              ListenableProvider<ValueNotifier<AppMode>>.value(value: _selectingAppModeNotifier),
              ChangeNotifierProvider<Selection<AvesEntry>>.value(value: selection),
            ],
            child: child,
          );
        }

        return child;
      },
    );
    await Navigator.maybeOf(context)?.push(route);

    // reset track viewer entry
    if (animate) {
      // TODO TLAD fix timing when transition is incomplete, e.g. when going back while going to the viewer
      await Future.delayed(route.reverseTransitionDuration * timeDilation);
    }
    viewerEntryNotifier.value = null;
  }
}

class _CollectionSectionedContent extends StatefulWidget {
  final CollectionLens collection;
  final ValueNotifier<bool> isScrollingNotifier;
  final ScrollController scrollController;
  final TileLayout tileLayout;
  final bool selectable;

  const new({
    required this.collection,
    required this.isScrollingNotifier,
    required this.scrollController,
    required this.tileLayout,
    required this.selectable,
  });

  @override
  State<_CollectionSectionedContent> createState() => _CollectionSectionedContentState();
}

class _CollectionSectionedContentState extends State<_CollectionSectionedContent> {
  final ValueNotifier<double> _appBarHeightNotifier = ValueNotifier(0);
  final ValueNotifier<String?> _visibleMonthNotifier = ValueNotifier(null);
  (int, int)? _visibleYearMonth;
  final GlobalKey _scrollableKey = GlobalKey(debugLabel: 'thumbnail-collection-scrollable');

  CollectionLens get collection => widget.collection;

  TileLayout get tileLayout => widget.tileLayout;

  ScrollController get scrollController => widget.scrollController;

  @override
  void initState() {
    super.initState();
    _appBarHeightNotifier.addListener(_onAppBarHeightChanged);
    scrollController.addListener(_updateVisibleMonth);
  }

  @override
  void didUpdateWidget(covariant _CollectionSectionedContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scrollController != widget.scrollController) {
      oldWidget.scrollController.removeListener(_updateVisibleMonth);
      scrollController.addListener(_updateVisibleMonth);
    }
  }

  @override
  void dispose() {
    _appBarHeightNotifier.dispose();
    _visibleMonthNotifier.dispose();
    scrollController.removeListener(_updateVisibleMonth);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scrollView = AnimationLimiter(
      child: _CollectionScrollView(
        scrollableKey: _scrollableKey,
        collection: collection,
        appBar: CollectionAppBar(
          appBarHeightNotifier: _appBarHeightNotifier,
          scrollController: scrollController,
          collection: collection,
        ),
        appBarHeightNotifier: _appBarHeightNotifier,
        isScrollingNotifier: widget.isScrollingNotifier,
        scrollController: scrollController,
      ),
    );

    final scaler = _CollectionScaler(
      scrollableKey: _scrollableKey,
      appBarHeightNotifier: _appBarHeightNotifier,
      tileLayout: tileLayout,
      child: scrollView,
    );

    final selector = GridSelectionGestureDetector<AvesEntry>(
      scrollableKey: _scrollableKey,
      selectable: widget.selectable,
      items: collection.sortedEntries,
      scrollController: scrollController,
      appBarHeightNotifier: _appBarHeightNotifier,
      child: scaler,
    );

    final content = GridItemTracker<AvesEntry>(
      scrollableKey: _scrollableKey,
      tileLayout: tileLayout,
      appBarHeightNotifier: _appBarHeightNotifier,
      scrollController: scrollController,
      child: selector,
    );
    final chinaBrowsing = context.read<AppFlavor>() == .china && context.select<ValueNotifier<AppMode>, AppMode>((notifier) => notifier.value) == .main && !settings.useTvLayout && collection.filters.isEmpty;
    if (!chinaBrowsing) return content;
    final isSelecting = context.select<Selection<AvesEntry>, bool>((selection) => selection.isSelecting);

    return Stack(
      children: [
        content,
        if (!isSelecting)
          Positioned(
            top: MediaQuery.paddingOf(context).top + 8,
            left: 14,
            right: 14,
            child: Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: ValueListenableBuilder<String?>(
                      valueListenable: _visibleMonthNotifier,
                      builder: (context, month, child) => month == null ? const SizedBox.shrink() : _ChinaMonthIndicator(month: month),
                    ),
                  ),
                ),
                _ChinaOverflowButton(
                  onSelect: () => context.read<Selection<AvesEntry>>().select(),
                  onOpenTrash: () => OpenChinaTrashNotification().dispatch(context),
                ),
              ],
            ),
          ),
      ],
    );
  }

  void _onAppBarHeightChanged() => setState(() {});

  void _updateVisibleMonth() {
    if (!mounted || !scrollController.hasClients || widget.collection.sortFactor != EntrySortFactor.date) {
      _visibleYearMonth = null;
      _visibleMonthNotifier.value = null;
      return;
    }
    final contentOffset = scrollController.offset - _appBarHeightNotifier.value;
    if (contentOffset < 56) {
      _visibleYearMonth = null;
      _visibleMonthNotifier.value = null;
      return;
    }
    final sections = context.read<SectionedListLayout<AvesEntry>>().sectionLayouts;
    if (sections.isEmpty) return;
    final targetOffset = contentOffset + 24;
    var low = 0;
    var high = sections.length;
    while (low < high) {
      final middle = (low + high) ~/ 2;
      if (sections[middle].maxOffset <= targetOffset) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    final sectionKey = sections[low.clamp(0, sections.length - 1)].sectionKey;
    if (sectionKey is! EntryDateSectionKey || sectionKey.year == null || sectionKey.month == null) {
      _visibleYearMonth = null;
      _visibleMonthNotifier.value = null;
      return;
    }
    final yearMonth = (sectionKey.year!, sectionKey.month!);
    if (_visibleYearMonth == yearMonth) return;
    _visibleYearMonth = yearMonth;
    final date = settings.calendar.ops.fromYearMonthDay(sectionKey.year, sectionKey.month, 1);
    _visibleMonthNotifier.value = settings.avesLocale.yMMMM(date);
  }
}

class const _ChinaMonthIndicator({required final String month}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface.withValues(alpha: .90),
        borderRadius: const BorderRadius.all(Radius.circular(20)),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: .45)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Text(
          month,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}

enum _ChinaOverflowAction { select, trash }

class const _ChinaOverflowButton({required final VoidCallback onSelect, required final VoidCallback onOpenTrash}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: 40,
      child: ModernGallerySurface(
        onImage: true,
        liquidGlass: true,
        denseGlass: true,
        glassOpacityFactor: .9,
        borderRadius: const BorderRadius.all(Radius.circular(20)),
        child: IconButton(
          key: const Key('china-gallery-overflow-button'),
          tooltip: MaterialLocalizations.of(context).showMenuTooltip,
          icon: const Icon(LucideIcons.ellipsisVertical, size: 20),
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: 40, height: 40),
          onPressed: () => _showGlassMenu(context),
        ),
      ),
    );
  }

  Future<void> _showGlassMenu(BuildContext context) async {
    final action = await showGeneralDialog<_ChinaOverflowAction>(
      context: context,
      barrierDismissible: true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 140),
      transitionBuilder: (context, animation, secondaryAnimation, child) => FadeTransition(opacity: animation, child: child),
      pageBuilder: (dialogContext, animation, secondaryAnimation) => SafeArea(
        child: Align(
          alignment: Alignment.topRight,
          child: Padding(
            padding: const EdgeInsets.only(top: 56, right: 14),
            child: SizedBox(
              width: 196,
              child: ModernGallerySurface(
                onImage: true,
                liquidGlass: true,
                denseGlass: true,
                glassOpacityFactor: .9,
                borderRadius: const BorderRadius.all(Radius.circular(24)),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _ChinaOverflowMenuItem(
                      icon: LucideIcons.listChecks,
                      label: dialogContext.l10n.collectionSelectPageTitle,
                      onTap: () => Navigator.of(dialogContext).pop(_ChinaOverflowAction.select),
                    ),
                    _ChinaOverflowMenuItem(
                      icon: LucideIcons.trash2,
                      label: dialogContext.l10n.filterBinLabel,
                      onTap: () => Navigator.of(dialogContext).pop(_ChinaOverflowAction.trash),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );

    if (!context.mounted) return;
    switch (action) {
      case _ChinaOverflowAction.select:
        onSelect();
      case _ChinaOverflowAction.trash:
        onOpenTrash();
      case null:
        break;
    }
  }
}

class const _ChinaOverflowMenuItem({required final IconData icon, required final String label, required final VoidCallback onTap}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: const BorderRadius.all(Radius.circular(24)),
    child: SizedBox(
      height: 48,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            Icon(icon, size: 19),
            const SizedBox(width: 12),
            Text(label, style: Theme.of(context).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    ),
  );
}

class _CollectionScaler extends StatelessWidget {
  final GlobalKey scrollableKey;
  final ValueNotifier<double> appBarHeightNotifier;
  final TileLayout tileLayout;
  final Widget child;

  const new({
    required this.scrollableKey,
    required this.appBarHeightNotifier,
    required this.tileLayout,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final (tileSpacing, horizontalPadding) = context.select<TileExtentController, (double, double)>((v) => (v.spacing, v.horizontalPadding));
    final brightness = Theme.of(context).brightness;
    final borderColor = DecoratedThumbnail.borderColor(context);
    final borderWidth = DecoratedThumbnail.borderWidth(context);
    return GridScaleGestureDetector<AvesEntry>(
      scrollableKey: scrollableKey,
      tileLayout: tileLayout,
      heightForWidth: (width) => width,
      gridBuilder: (center, tileSize, child) => CustomPaint(
        painter: FixedExtentGridPainter(
          tileLayout: tileLayout,
          tileCenter: center,
          tileSize: tileSize,
          spacing: tileSpacing,
          horizontalPadding: horizontalPadding,
          borderWidth: borderWidth,
          borderRadius: Radius.zero,
          color: borderColor,
          textDirection: Directionality.of(context),
        ),
        child: child,
      ),
      scaledItemBuilder: (entry, tileSize) => EntryListDetailsTheme(
        extent: tileSize.height,
        child: Tile(
          entry: entry,
          thumbnailExtent: context.read<TileExtentController>().effectiveExtentMax,
          tileLayout: tileLayout,
        ),
      ),
      mosaicItemBuilder: (index, targetExtent) => DecoratedBox(
        decoration: BoxDecoration(
          color: ThumbnailImage.computeLoadingBackgroundColor(index * 10, brightness).withValues(alpha: .9),
          border: Border.all(
            color: borderColor,
            width: borderWidth,
          ),
        ),
      ),
      child: child,
    );
  }
}

class _CollectionScrollView extends StatefulWidget {
  final GlobalKey scrollableKey;
  final CollectionLens collection;
  final Widget appBar;
  final ValueNotifier<double> appBarHeightNotifier;
  final ValueNotifier<bool> isScrollingNotifier;
  final ScrollController scrollController;

  const new({
    required this.scrollableKey,
    required this.collection,
    required this.appBar,
    required this.appBarHeightNotifier,
    required this.isScrollingNotifier,
    required this.scrollController,
  });

  @override
  State<_CollectionScrollView> createState() => _CollectionScrollViewState();
}

class _CollectionScrollViewState extends State<_CollectionScrollView> with WidgetsBindingObserver {
  Timer? _scrollMonitoringTimer;
  bool _checkingStoragePermission = false;

  @override
  void initState() {
    super.initState();
    _registerWidget(widget);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didUpdateWidget(covariant _CollectionScrollView oldWidget) {
    super.didUpdateWidget(oldWidget);
    _unregisterWidget(oldWidget);
    _registerWidget(widget);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _unregisterWidget(widget);
    _stopScrollMonitoringTimer();
    super.dispose();
  }

  void _registerWidget(_CollectionScrollView widget) {
    widget.collection.addListener(_onCollectionChanged);
    widget.collection.filterChangeNotifier.addListener(_scrollToTop);
    widget.collection.layoutChangeNotifier.addListener(_scrollToTop);
    widget.scrollController.addListener(_onScrollChanged);
  }

  void _unregisterWidget(_CollectionScrollView widget) {
    widget.collection.removeListener(_onCollectionChanged);
    widget.collection.filterChangeNotifier.removeListener(_scrollToTop);
    widget.collection.layoutChangeNotifier.removeListener(_scrollToTop);
    widget.scrollController.removeListener(_onScrollChanged);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == .resumed && _checkingStoragePermission) {
      _checkingStoragePermission = false;
      _isStoragePermissionGranted.then((granted) {
        if (granted) {
          widget.collection.source.init(scope: CollectionSource.fullScope);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scrollView = _buildScrollView(widget.appBar, widget.collection);
    return settings.useTvLayout ? scrollView : _buildDraggableScrollView(scrollView, widget.collection);
  }

  Widget _buildDraggableScrollView(Widget scrollView, CollectionLens collection) {
    return ValueListenableBuilder<double>(
      valueListenable: widget.appBarHeightNotifier,
      builder: (context, appBarHeight, child) {
        return Selector<MediaQueryData, double>(
          selector: (context, mq) => mq.effectiveBottomPadding,
          builder: (context, mqPaddingBottom, child) {
            return Selector<Settings, bool>(
              selector: (context, s) => s.enableBottomNavigationBar,
              builder: (context, enableBottomNavigationBar, child) {
                final canNavigate = context.select<ValueNotifier<AppMode>, bool>((v) => v.value.canNavigate);
                final showBottomNavigationBar = canNavigate && enableBottomNavigationBar;
                final navBarHeight = showBottomNavigationBar ? (context.read<AppFlavor>() == .china ? AppBottomNavBar.chinaHeight : AppBottomNavBar.height) : 0;
                return Selector<SectionedListLayout<AvesEntry>, List<SectionLayout>>(
                  selector: (context, layout) => layout.sectionLayouts,
                  builder: (context, sectionLayouts, child) {
                    final scrollController = widget.scrollController;
                    final offsetIncrementSnapThreshold = context.select<TileExtentController, double>((v) => (v.extentNotifier.value + v.spacing) / 4);
                    return DraggableScrollbar(
                      backgroundColor: Colors.white,
                      scrollThumbSize: AvesScrollThumb.thumbSize,
                      scrollThumbBuilder: AvesScrollThumb.builder(
                        height: AvesScrollThumb.thumbHeight,
                        backgroundColor: Colors.white,
                      ),
                      controller: scrollController,
                      dragOffsetSnapper: (scrollOffset, offsetIncrement) {
                        if (offsetIncrement > offsetIncrementSnapThreshold && scrollOffset < scrollController.position.maxScrollExtent) {
                          final section = sectionLayouts.firstWhereOrNull((section) => section.hasChildAtOffset(scrollOffset));
                          if (section != null) {
                            if (section.maxOffset - section.minOffset < scrollController.position.viewportDimension) {
                              // snap to section header
                              return section.minOffset;
                            } else {
                              // snap to content row
                              final index = section.getMinChildIndexForScrollOffset(scrollOffset);
                              return section.indexToLayoutOffset(index);
                            }
                          }
                        }
                        return scrollOffset;
                      },
                      scrollCrumbsBuilder: () => _getScrollCrumbs(sectionLayouts),
                      padding: EdgeInsets.only(
                        // padding to keep scroll thumb between app bar above and nav bar below
                        top: appBarHeight,
                        bottom: navBarHeight + mqPaddingBottom,
                      ),
                      labelTextBuilder: (offsetY) => CollectionDraggableThumbLabel(
                        collection: collection,
                        offsetY: offsetY,
                      ),
                      crumbTextBuilder: (label) => DraggableCrumbLabel(label: label),
                      child: scrollView,
                    );
                  },
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _buildScrollView(Widget appBar, CollectionLens collection) {
    return CustomScrollView(
      key: widget.scrollableKey,
      primary: true,
      // workaround to prevent scrolling the app bar away
      // when there is no content and we use `SliverFillRemaining`
      physics: collection.isEmpty
          ? const NeverScrollableScrollPhysics()
          : SloppyScrollPhysics(
              gestureSettings: MediaQuery.gestureSettingsOf(context),
              parent: const AlwaysScrollableScrollPhysics(),
            ),
      scrollCacheExtent: ScrollCacheExtent.pixels(context.select<TileExtentController, double>((controller) => controller.effectiveExtentMax)),
      slivers: [
        appBar,
        collection.isEmpty
            ? SliverFillRemaining(
                hasScrollBody: false,
                child: _buildEmptyContent(collection),
              )
            : const SectionedListSliver<AvesEntry>(),
        if (!collection.isEmpty && collection.filters.contains(TrashFilter.instance) && context.read<AppFlavor>() == .china) const SliverToBoxAdapter(child: SizedBox(height: 72)),
        const NavBarPaddingSliver(),
        const BottomPaddingSliver(),
        const TvTileGridBottomPaddingSliver(),
      ],
    );
  }

  Widget _buildEmptyContent(CollectionLens collection) {
    final source = collection.source;
    return ValueListenableBuilder<SourceState>(
      valueListenable: source.stateNotifier,
      builder: (context, sourceState, child) {
        if (sourceState == SourceState.loading) {
          return LoadingEmptyContent(source: source);
        }

        return FutureBuilder<bool>(
          future: _isStoragePermissionGranted,
          builder: (context, snapshot) {
            final granted = snapshot.data ?? true;
            Widget? bottom = granted
                ? null
                : Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: AvesOutlinedButton(
                      label: context.l10n.collectionEmptyGrantAccessButtonLabel,
                      onPressed: () async {
                        if (await openAppSettings()) {
                          _checkingStoragePermission = true;
                        }
                      },
                    ),
                  );

            if (collection.filters.any((filter) => filter is FavouriteFilter)) {
              return EmptyContent(
                icon: AIcons.favourite,
                text: context.l10n.collectionEmptyFavourites,
                bottom: bottom,
              );
            }
            if (collection.filters.any((filter) => filter is MimeFilter && filter.mime == MimeTypes.anyVideo)) {
              return EmptyContent(
                icon: AIcons.video,
                text: context.l10n.collectionEmptyVideos,
                bottom: bottom,
              );
            }
            if (context.read<AppFlavor>() == .china && collection.filters.contains(TrashFilter.instance)) {
              final emptyLabel = Localizations.localeOf(context).languageCode == 'zh' ? '回收站为空' : 'Recycle bin is empty';
              final color = Theme.of(context).colorScheme.onSurfaceVariant;
              return Align(
                alignment: const FractionalOffset(.5, .35),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(LucideIcons.trash2, size: 48, color: color),
                    const SizedBox(height: 12),
                    Text(emptyLabel, style: Theme.of(context).textTheme.bodyLarge?.copyWith(color: color)),
                    ?bottom,
                  ],
                ),
              );
            }
            return EmptyContent(
              icon: AIcons.image,
              text: context.l10n.collectionEmptyImages,
              bottom: bottom,
            );
          },
        );
      },
    );
  }

  void _onCollectionChanged() {
    _sanitizeSelection(context);
  }

  void _sanitizeSelection(BuildContext context) {
    final selection = context.read<Selection<AvesEntry>?>();
    if (selection == null || !selection.isSelecting) return;

    // check whether selection items are still within the filtered collection
    final collectionEntries = widget.collection.sortedEntries;
    final toRemove = selection.selectedItems.whereNot(collectionEntries.contains).toSet();
    if (toRemove.isNotEmpty) {
      selection.removeFromSelection(toRemove);
      if (selection.selectedItemCount == 0) {
        selection.browse();
      }
    }
  }

  void _scrollToTop() => widget.scrollController.jumpTo(0);

  void _onScrollChanged() {
    widget.isScrollingNotifier.value = true;
    _stopScrollMonitoringTimer();
    _scrollMonitoringTimer = Timer(ADurations.collectionScrollMonitoringTimerDelay, () {
      widget.isScrollingNotifier.value = false;
    });
  }

  void _stopScrollMonitoringTimer() => _scrollMonitoringTimer?.cancel();

  Map<double, String> _getScrollCrumbs(List<SectionLayout> sectionLayouts) {
    final crumbs = <double, String>{};
    if (sectionLayouts.length <= 1) return crumbs;

    final maxOffset = sectionLayouts.last.maxOffset;
    void addAlbums(CollectionLens collection, List<SectionLayout> sectionLayouts, Map<double, String> crumbs) {
      final source = collection.source;
      sectionLayouts.forEach((section) {
        final directory = (section.sectionKey as EntryAlbumSectionKey).directory;
        if (directory != null) {
          final label = source.getStoredAlbumDisplayName(context, directory);
          crumbs[section.minOffset / maxOffset] = label;
        }
      });
    }

    final collection = widget.collection;
    switch (collection.sortFactor) {
      case .date:
        switch (collection.sectionFactor) {
          case .album:
            addAlbums(collection, sectionLayouts, crumbs);
          case .month:
          case .day:
            final firstKey = sectionLayouts.first.sectionKey;
            final lastKey = sectionLayouts.last.sectionKey;
            if (firstKey is EntryDateSectionKey && lastKey is EntryDateSectionKey) {
              if (firstKey != EntryDateSectionKey.unknown && lastKey != EntryDateSectionKey.unknown) {
                final locale = settings.avesLocale;
                final calendar = settings.calendar;
                final calOps = calendar.ops;

                final oldest = calOps.fromYearMonthDay(firstKey.year, firstKey.month, firstKey.day);
                final newest = calOps.fromYearMonthDay(lastKey.year, lastKey.month, lastKey.day);

                final dateFormatter = (newest.difference(oldest).inHumanDays).abs() > calendar.maxDaysInYear ? locale.y : locale.MMM;
                String? lastLabel;
                sectionLayouts.forEach((section) {
                  final k = section.sectionKey as EntryDateSectionKey;
                  if (k != EntryDateSectionKey.unknown) {
                    final label = dateFormatter(calOps.fromYearMonthDay(k.year, k.month, k.day));
                    if (label != lastLabel) {
                      crumbs[section.minOffset / maxOffset] = label;
                      lastLabel = label;
                    }
                  }
                });
              }
            }
          case .none:
            break;
        }
      case .name:
      case .path:
        addAlbums(collection, sectionLayouts, crumbs);
      case .rating:
      case .size:
      case .duration:
        break;
    }
    return crumbs;
  }

  Future<bool> get _isStoragePermissionGranted => Future.wait(Permissions.storage.map((v) => v.status)).then((v) => v.any((status) => status.isGranted));
}
