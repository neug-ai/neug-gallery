import 'dart:async';

import 'package:aves/app_flavor.dart';
import 'package:aves/app_mode.dart';
import 'package:aves/model/entry/entry.dart';
import 'package:aves/model/filters/filters.dart';
import 'package:aves/model/filters/query.dart';
import 'package:aves/model/filters/trash.dart';
import 'package:aves/model/highlight.dart';
import 'package:aves/model/selection.dart';
import 'package:aves/model/settings/settings.dart';
import 'package:aves/model/source/collection_lens.dart';
import 'package:aves/model/source/collection_source.dart';
import 'package:aves/theme/durations.dart';
import 'package:aves/view/view.dart';
import 'package:aves/widgets/collection/collection_grid.dart';
import 'package:aves/widgets/collection/entry_set_action_delegate.dart';
import 'package:aves/widgets/common/basic/draggable_scrollbar/notifications.dart';
import 'package:aves/widgets/common/basic/insets.dart';
import 'package:aves/widgets/common/basic/scaffold.dart';
import 'package:aves/widgets/common/behaviour/pop/double_back.dart';
import 'package:aves/widgets/common/behaviour/pop/scope.dart';
import 'package:aves/widgets/common/behaviour/pop/tv_navigation.dart';
import 'package:aves/widgets/common/extensions/build_context.dart';
import 'package:aves/widgets/common/fx/modern_gallery_surface.dart';
import 'package:aves/widgets/common/identity/aves_fab.dart';
import 'package:aves/widgets/common/providers/query_provider.dart';
import 'package:aves/widgets/common/providers/selection_provider.dart';
import 'package:aves/widgets/dialogs/aves_confirmation_dialog.dart';
import 'package:aves/widgets/navigation/drawer/app_drawer.dart';
import 'package:aves/widgets/navigation/nav_bar/nav_bar.dart';
import 'package:aves/widgets/navigation/tv_rail.dart';
import 'package:aves_model/aves_model.dart';
import 'package:collection/collection.dart';
import 'package:flutter/rendering.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class CollectionPage extends StatefulWidget {
  static const routeName = '/collection';

  final CollectionSource source;
  final Set<CollectionFilter?>? filters;
  final bool Function(AvesEntry element)? highlightTest;

  const new({
    super.key,
    required this.source,
    required this.filters,
    this.highlightTest,
  });

  @override
  State<CollectionPage> createState() => _CollectionPageState();
}

class _CollectionPageState extends State<CollectionPage> {
  final Set<StreamSubscription> _subscriptions = {};
  final ValueNotifier<bool> _chinaNavVisible = ValueNotifier(true);
  bool _emptyingTrash = false;
  late CollectionLens _collection;
  final StreamController<DraggableScrollbarEvent> _draggableScrollBarEventStreamController = StreamController.broadcast();

  @override
  void initState() {
    // do not seed this widget with the collection, but control its lifecycle here instead,
    // as the collection properties may change and they should not be reset by a widget update (e.g. with theme change)
    _collection = CollectionLens(
      source: widget.source,
      filters: widget.filters,
    );
    super.initState();
    _subscriptions.add(
      settings.updateStream.where((event) => event.key == SettingKeys.enableBinKey).listen((_) {
        if (!settings.enableBin) {
          _collection.removeFilter(TrashFilter.instance);
        }
      }),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkInitHighlight());
  }

  @override
  void dispose() {
    _subscriptions
      ..forEach((sub) => sub.cancel())
      ..clear();
    _collection.dispose();
    _chinaNavVisible.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final useTvLayout = settings.useTvLayout;
    final minimalGallery = context.read<AppFlavor>() == .china;
    final chinaTrash = minimalGallery && _collection.filters.contains(TrashFilter.instance);
    final liveFilter = _collection.filters.firstWhereOrNull(
      (v) => v is QueryFilter && v.live,
    ) as QueryFilter?;
    return SelectionProvider<AvesEntry>(
      toSelectableItems: (entry) => entry.toSelectableItems(),
      child: Selector<Selection<AvesEntry>, (bool, int)>(
        selector: (context, selection) => (selection.isSelecting, selection.selectedItemCount),
        builder: (context, selectionResult, child) {
          final (isSelecting, selectedItemCount) = selectionResult;
          final body = QueryProvider(
            startEnabled: !minimalGallery && settings.getShowTitleQuery(context.currentRouteName!),
            initialQuery: liveFilter?.query,
            child: Builder(
              builder: (context) {
                return AvesPopScope(
                  handlers: [
                    APopHandler(
                      canPop: (context) => context.select<Selection<AvesEntry>, bool>(
                        (v) => !v.isSelecting,
                      ),
                      onPopBlocked: (context) => context.read<Selection<AvesEntry>>().browse(),
                    ),
                    tvNavigationPopHandler,
                    doubleBackPopHandler,
                  ],
                  child: GestureAreaProtectorStack(
                    child: DirectionalSafeArea(
                      start: !useTvLayout,
                      top: false,
                      bottom: false,
                      child: const CollectionGrid(
                        // key is expected by test driver
                        key: Key('collection-grid'),
                        settingsRouteKey: CollectionPage.routeName,
                      ),
                    ),
                  ),
                );
              },
            ),
          );

          Widget page;
          if (useTvLayout) {
            page = AvesScaffold(
              body: Row(
                children: [
                  TvRail(
                    controller: context.read<TvRailController>(),
                    currentCollection: _collection,
                  ),
                  Expanded(child: body),
                ],
              ),
              resizeToAvoidBottomInset: false,
              extendBody: true,
            );
          } else {
            page = Selector<Settings, bool>(
              selector: (context, s) => minimalGallery || s.enableBottomNavigationBar,
              builder: (context, enableBottomNavigationBar, child) {
                final canNavigate = context.select<ValueNotifier<AppMode>, bool>(
                  (v) => v.value.canNavigate,
                );
                final showBottomNavigationBar = canNavigate && enableBottomNavigationBar && (!minimalGallery || (!isSelecting && !chinaTrash));
                final chinaBrowse = minimalGallery && !isSelecting && !chinaTrash && _collection.filters.isEmpty;
                final pageBody = chinaBrowse
                    ? NotificationListener<UserScrollNotification>(
                        onNotification: _onChinaScroll,
                        child: GestureDetector(
                          behavior: HitTestBehavior.translucent,
                          onTap: _toggleChinaNav,
                          child: body,
                        ),
                      )
                    : chinaTrash
                    ? _buildChinaTrashBody(context, body)
                    : body;

                return NotificationListener<DraggableScrollbarNotification>(
                  onNotification: (notification) {
                    _draggableScrollBarEventStreamController.add(
                      notification.event,
                    );
                    return false;
                  },
                  child: AvesScaffold(
                    body: pageBody,
                    floatingActionButton: chinaTrash
                        ? null
                        : _buildFab(
                            context,
                            isSelecting,
                            selectedItemCount,
                          ),
                    drawer: canNavigate && !minimalGallery ? AppDrawer(currentCollection: _collection) : null,
                    bottomNavigationBar: showBottomNavigationBar
                        ? ValueListenableBuilder<bool>(
                            valueListenable: _chinaNavVisible,
                            builder: (context, visible, child) => AppBottomNavBar(
                              events: _draggableScrollBarEventStreamController.stream,
                              currentCollection: _collection,
                              visible: !minimalGallery || visible,
                            ),
                          )
                        : null,
                    resizeToAvoidBottomInset: false,
                    extendBody: true,
                  ),
                );
              },
            );
          }
          // this provider should be above `TvRail`
          return ChangeNotifierProvider<CollectionLens>.value(
            value: _collection,
            child: NotificationListener<OpenChinaTrashNotification>(
              onNotification: (notification) {
                _openChinaTrash();
                return true;
              },
              child: page,
            ),
          );
        },
      ),
    );
  }

  bool _onChinaScroll(UserScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    switch (notification.direction) {
      case ScrollDirection.reverse:
        if (notification.metrics.pixels > 40) _chinaNavVisible.value = false;
      case ScrollDirection.forward:
        _chinaNavVisible.value = true;
      case ScrollDirection.idle:
        break;
    }
    return false;
  }

  void _toggleChinaNav() => _chinaNavVisible.value = !_chinaNavVisible.value;

  Future<void> _openChinaTrash() async {
    if (!mounted || _collection.filters.contains(TrashFilter.instance)) return;
    // China minimal mode skips this lookup at startup; load paths only when the
    // user opens the bin so its thumbnails and permanent deletion target the
    // actual trashed files.
    await widget.source.loadTrashDetails();
    if (!mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        settings: const RouteSettings(name: CollectionPage.routeName),
        builder: (context) => CollectionPage(
          source: widget.source,
          filters: {TrashFilter.instance},
        ),
      ),
    );
  }

  Widget _buildChinaTrashBody(BuildContext context, Widget grid) => Stack(
    fit: StackFit.expand,
    children: [
      grid,
      Positioned(
        top: MediaQuery.paddingOf(context).top + 8,
        left: 14,
        right: 14,
        child: SizedBox(
          height: 48,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Positioned(
                left: 48,
                right: 48,
                child: Align(
                  alignment: Alignment.center,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 132),
                    child: ModernGallerySurface(
                      onImage: true,
                      liquidGlass: true,
                      viewerChrome: true,
                      borderRadius: const BorderRadius.all(Radius.circular(22)),
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: SizedBox(
                        height: 44,
                        child: Center(
                          widthFactor: 1,
                          child: Text(context.l10n.filterBinLabel, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                child: SizedBox.square(
                  dimension: 42,
                  child: ModernGallerySurface(
                    onImage: true,
                    liquidGlass: true,
                    viewerChrome: true,
                    borderRadius: const BorderRadius.all(Radius.circular(21)),
                    child: IconButton(
                      key: const Key('china-trash-back'),
                      tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints.tightFor(width: 42, height: 42),
                      icon: const Icon(LucideIcons.arrowLeft, size: 20),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      Positioned(
        left: 0,
        right: 0,
        bottom: MediaQuery.paddingOf(context).bottom + 12,
        child: Center(
          child: ListenableBuilder(
            listenable: _collection,
            builder: (trashContext, child) {
              final enabled = !_emptyingTrash && !settings.isReadOnly && _collection.entryCount > 0;
              return Opacity(
                opacity: enabled ? 1 : .5,
                child: SizedBox(
                  width: 160,
                  height: 48,
                  child: ModernGallerySurface(
                    onImage: true,
                    liquidGlass: true,
                    denseGlass: true,
                    glassOpacityFactor: .9,
                    borderRadius: const BorderRadius.all(Radius.circular(24)),
                    child: InkWell(
                      key: const Key('china-trash-empty'),
                      borderRadius: const BorderRadius.all(Radius.circular(24)),
                      onTap: enabled ? () => _emptyChinaTrash(trashContext) : null,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(LucideIcons.trash2, size: 18),
                          const SizedBox(width: 8),
                          Text(context.l10n.collectionActionEmptyBin, style: Theme.of(context).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700)),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    ],
  );

  Future<void> _emptyChinaTrash(BuildContext context) async {
    if (_emptyingTrash || settings.isReadOnly) return;
    final entries = widget.source.trashedEntries;
    if (entries.isEmpty) return;
    setState(() => _emptyingTrash = true);
    try {
      final confirmed = await showBottomConfirmationDialog(
        context: context,
        title: context.l10n.collectionActionEmptyBin,
        message: '${context.l10n.deleteEntriesConfirmationDialogMessage(entries.length)}\n${context.l10n.settingsDisablingBinWarningDialogMessage}',
        ok: context.l10n.deleteButtonLabel,
      );
      if (!confirmed || !context.mounted) return;
      await EntrySetActionDelegate().doDelete(
        context: context,
        entries: entries,
        enableBin: false,
        alreadyConfirmed: true,
      );
    } finally {
      if (mounted) setState(() => _emptyingTrash = false);
    }
  }

  Widget? _buildFab(
    BuildContext context,
    bool isSelecting,
    int selectedItemCount,
  ) {
    final actionDelegate = EntrySetActionDelegate();
    final action = EntrySetActions.fab.firstWhereOrNull((action) {
      return actionDelegate.isVisible(
        action,
        appMode: context.watch<ValueNotifier<AppMode>>().value,
        isSelecting: isSelecting,
        itemCount: _collection.entryCount,
        selectedItemCount: selectedItemCount,
        isTrash: _collection.filters.contains(TrashFilter.instance),
      );
    });

    if (action != null) {
      final canApply = actionDelegate.canApply(
        action,
        isSelecting: isSelecting,
        collection: _collection,
        selectedItemCount: selectedItemCount,
      );

      return AvesFab(
        tooltip: action.getText(context),
        icon: action.getIcon(),
        onPressed: canApply ? () => actionDelegate.onActionSelected(context, action) : null,
      );
    }

    return null;
  }

  Future<void> _checkInitHighlight() async {
    final highlightTest = widget.highlightTest;
    if (highlightTest == null) return;

    final item = _collection.sortedEntries.firstWhereOrNull(highlightTest);
    if (item == null) return;

    final delayDuration = context.read<DurationsData>().staggeredAnimationPageTarget;
    await Future.delayed(delayDuration + ADurations.highlightScrollInitDelay);

    if (!mounted) return;
    final animate = context.read<Settings>().animate;
    context.read<HighlightInfo>().trackItem(
      item,
      animate: animate,
      highlightItem: item,
    );
  }
}
