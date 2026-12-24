import 'dart:async';

import 'package:aves/app_flavor.dart';
import 'package:aves/model/entry/entry.dart';
import 'package:aves/model/entry/extensions/multipage.dart';
import 'package:aves/model/filters/filters.dart';
import 'package:aves/model/selection.dart';
import 'package:aves/model/source/collection_lens.dart';
import 'package:aves/theme/durations.dart';
import 'package:aves/widgets/common/basic/insets.dart';
import 'package:aves/widgets/common/basic/scaffold.dart';
import 'package:aves/widgets/common/basic/tv_edge_focus.dart';
import 'package:aves/widgets/viewer/action/entry_info_action_delegate.dart';
import 'package:aves/widgets/viewer/controls/notifications.dart';
import 'package:aves/widgets/viewer/details/full_metadata_page.dart';
import 'package:aves/widgets/viewer/details/photo_details_sheet.dart';
import 'package:aves/widgets/viewer/info/embedded/embedded_data_opener.dart';
import 'package:aves/widgets/viewer/info/info_app_bar.dart';
import 'package:aves/widgets/viewer/info/metadata/metadata_dir.dart';
import 'package:aves/widgets/viewer/multipage/conductor.dart';
import 'package:aves/widgets/viewer/page_entry_builder.dart';
import 'package:aves_model/aves_model.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class InfoPage extends StatefulWidget {
  final CollectionLens? collection;
  final ValueNotifier<AvesEntry?> entryNotifier;
  final ValueNotifier<bool> isScrollingNotifier;
  final ValueNotifier<double> pageInViewNotifier;

  const new({
    super.key,
    required this.collection,
    required this.entryNotifier,
    required this.isScrollingNotifier,
    required this.pageInViewNotifier,
  });

  @override
  State<StatefulWidget> createState() => _InfoPageState();
}

class _InfoPageState extends State<InfoPage> {
  final ScrollController _scrollController = ScrollController();
  bool _scrollStartFromTop = false;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final chinaDetails = context.read<AppFlavor>() == .china;
    final pageTheme = chinaDetails ? _chinaDetailsTheme(theme) : theme;
    return Theme(
      data: pageTheme,
      child: AvesScaffold(
        body: GestureAreaProtectorStack(
          child: SafeArea(
            bottom: false,
            child: NotificationListener<ScrollNotification>(
              onNotification: _handleTopScroll,
              child: ValueListenableBuilder<AvesEntry?>(
                valueListenable: widget.entryNotifier,
                builder: (context, mainEntry, child) {
                  if (mainEntry == null) return const SizedBox();

                  final isSelecting = context.select<Selection<AvesEntry>?, bool>((v) => v?.isSelecting ?? false);
                  Widget _buildContent({AvesEntry? pageEntry}) {
                    final targetEntry = pageEntry ?? mainEntry;
                    return EmbeddedDataOpener(
                      enabled: !isSelecting,
                      entry: targetEntry,
                      child: _InfoPageContent(
                        collection: widget.collection,
                        entry: targetEntry,
                        isScrollingNotifier: widget.isScrollingNotifier,
                        pageInViewNotifier: widget.pageInViewNotifier,
                        scrollController: _scrollController,
                        goToViewer: _goToViewer,
                      ),
                    );
                  }

                  return mainEntry.isStack
                      ? PageEntryBuilder(
                          multiPageController: context.read<MultiPageConductor>().getController(mainEntry),
                          builder: (pageEntry) => _buildContent(pageEntry: pageEntry),
                        )
                      : _buildContent();
                },
              ),
            ),
          ),
        ),
        resizeToAvoidBottomInset: false,
      ),
    );
  }

  ThemeData _chinaDetailsTheme(ThemeData theme) {
    final dark = theme.brightness == Brightness.dark;
    final background = dark ? const Color(0xFF15191F) : const Color(0xFFF4F6F8);
    final colors =
        ColorScheme.fromSeed(
          seedColor: const Color(0xFF647E91),
          brightness: theme.brightness,
        ).copyWith(
          surface: background,
          surfaceContainerLow: dark ? const Color(0xFF1D2229) : const Color(0xFFF9FAFB),
          surfaceContainer: dark ? const Color(0xFF252B33) : const Color(0xFFF0F3F6),
          surfaceContainerHigh: dark ? const Color(0xFF2B323A) : const Color(0xFFE8EDF1),
          surfaceContainerHighest: dark ? const Color(0xFF343C45) : const Color(0xFFE2E8ED),
          onSurface: dark ? const Color(0xFFF5F7F9) : const Color(0xFF20272F),
          onSurfaceVariant: dark ? const Color(0xFFB9C2CB) : const Color(0xFF5E6974),
        );
    return theme.copyWith(
      colorScheme: colors,
      scaffoldBackgroundColor: background,
      appBarTheme: theme.appBarTheme.copyWith(
        backgroundColor: background,
        foregroundColor: colors.onSurface,
        titleTextStyle: theme.appBarTheme.titleTextStyle?.copyWith(color: colors.onSurface),
      ),
    );
  }

  bool _handleTopScroll(ScrollNotification notification) {
    if (notification is ScrollStartNotification) {
      final metrics = notification.metrics;
      _scrollStartFromTop = metrics.pixels == metrics.minScrollExtent;
    }
    if (_scrollStartFromTop) {
      if (notification is ScrollUpdateNotification) {
        _scrollStartFromTop = notification.scrollDelta! < 0;
      } else if (notification is ScrollEndNotification) {
        _scrollStartFromTop = false;
      } else if (notification is OverscrollNotification) {
        if (notification.overscroll < 0) {
          _goToViewer();
          _scrollStartFromTop = false;
        }
      }
    }
    return false;
  }

  void _goToViewer() {
    ShowImageNotification().dispatch(context);
    if (_scrollController.hasClients && _scrollController.offset != 0) {
      _scrollController.jumpTo(0);
    }
  }
}

class _InfoPageContent extends StatefulWidget {
  final CollectionLens? collection;
  final AvesEntry entry;
  final ValueNotifier<bool> isScrollingNotifier;
  final ValueNotifier<double> pageInViewNotifier;
  final ScrollController scrollController;
  final VoidCallback goToViewer;

  const new({
    required this.collection,
    required this.entry,
    required this.isScrollingNotifier,
    required this.pageInViewNotifier,
    required this.scrollController,
    required this.goToViewer,
  });

  @override
  State<_InfoPageContent> createState() => _InfoPageContentState();
}

class _InfoPageContentState extends State<_InfoPageContent> {
  final Set<StreamSubscription> _subscriptions = {};
  late EntryInfoActionDelegate _actionDelegate;
  final ValueNotifier<bool> _isDetailsVisibleNotifier = ValueNotifier(false);
  final ValueNotifier<Map<String, MetadataDirectory>> _metadataNotifier = ValueNotifier({});
  final ValueNotifier<EntryAction?> _isEditingMetadataNotifier = ValueNotifier(null);

  static const _detailsVisibilityRatio = .2;

  CollectionLens? get collection => widget.collection;

  AvesEntry get entry => widget.entry;

  @override
  void initState() {
    super.initState();
    _registerWidget(widget);
    // necessary when animations are disabled and page is in full view from first frame
    _onPageInViewChanged();
  }

  @override
  void didUpdateWidget(covariant _InfoPageContent oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.entry != widget.entry) {
      _unregisterWidget(oldWidget);
      _registerWidget(widget);
      _isDetailsVisibleNotifier.value = false;
      _metadataNotifier.value = {};
      _onPageInViewChanged();
    }
  }

  @override
  void dispose() {
    _isDetailsVisibleNotifier.dispose();
    _metadataNotifier.dispose();
    _isEditingMetadataNotifier.dispose();
    _unregisterWidget(widget);
    super.dispose();
  }

  void _registerWidget(_InfoPageContent widget) {
    _actionDelegate = EntryInfoActionDelegate();
    _subscriptions.add(_actionDelegate.eventStream.listen(_onActionDelegateEvent));
    widget.pageInViewNotifier.addListener(_onPageInViewChanged);
  }

  void _unregisterWidget(_InfoPageContent widget) {
    _subscriptions
      ..forEach((sub) => sub.cancel())
      ..clear();
    widget.pageInViewNotifier.removeListener(_onPageInViewChanged);
  }

  void _onPageInViewChanged() {
    final inView = widget.pageInViewNotifier.value;
    _isDetailsVisibleNotifier.value |= inView > _detailsVisibilityRatio;
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<SelectFilterNotification>(
      onNotification: (notification) {
        _onFilterSelection(notification.filter);
        return true;
      },
      child: CustomScrollView(
        controller: widget.scrollController,
        slivers: [
          const SliverToBoxAdapter(
            child: TvEdgeFocus(),
          ),
          InfoAppBar(
            entry: entry,
            collection: collection,
            actionDelegate: _actionDelegate,
            metadataNotifier: _metadataNotifier,
            onBackPressed: widget.goToViewer,
            showSearch: false,
          ),
          ValueListenableBuilder<bool>(
            valueListenable: _isDetailsVisibleNotifier,
            builder: (context, visible, child) {
              return visible
                  ? PhotoDetailsSheet(
                      collection: collection,
                      entry: entry,
                      actionDelegate: _actionDelegate,
                      isScrollingNotifier: widget.isScrollingNotifier,
                      isEditingMetadataNotifier: _isEditingMetadataNotifier,
                      onFilterSelection: _onFilterSelection,
                      onOpenFullMetadata: _openFullMetadata,
                    )
                  : const SliverToBoxAdapter(child: SizedBox());
            },
          ),
          const BottomPaddingSliver(),
        ],
      ),
    );
  }

  void _onActionDelegateEvent(ActionEvent<EntryAction> event) {
    Future.delayed(ADurations.dialogTransitionLoose).then((_) {
      if (!mounted) return;
      if (event is ActionStartedEvent) {
        _isEditingMetadataNotifier.value = event.action;
      } else if (event is ActionEndedEvent) {
        _isEditingMetadataNotifier.value = null;
      }
    });
  }

  void _onFilterSelection(CollectionFilter filter) {
    if (!mounted) return;
    SelectFilterNotification(filter).dispatch(context);
  }

  void _openFullMetadata() {
    Navigator.maybeOf(context)?.push(
      MaterialPageRoute(
        settings: const RouteSettings(name: FullMetadataPage.routeName),
        builder: (context) => FullMetadataPage(
          collection: collection,
          entry: entry,
          onFilterSelection: _onFilterSelection,
        ),
      ),
    );
  }
}
