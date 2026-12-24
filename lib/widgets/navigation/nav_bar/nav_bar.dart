import 'package:aves/app_flavor.dart';
import 'package:aves/app_mode.dart';
import 'package:aves/model/filters/trash.dart';
import 'package:aves/model/settings/settings.dart';
import 'package:aves/model/source/collection_lens.dart';
import 'package:aves/widgets/collection/collection_page.dart';
import 'package:aves/widgets/common/basic/draggable_scrollbar/notifications.dart';
import 'package:aves/widgets/common/extensions/build_context.dart';
import 'package:aves/widgets/common/extensions/media_query.dart';
import 'package:aves/widgets/common/fx/modern_gallery_surface.dart';
import 'package:aves/widgets/common/identity/aves_app_bar.dart';
import 'package:aves/widgets/filter_grids/albums_page.dart';
import 'package:aves/widgets/navigation/nav_bar/floating.dart';
import 'package:aves/widgets/navigation/nav_item.dart';
import 'package:collection/collection.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class AppBottomNavBar extends StatefulWidget {
  final Stream<DraggableScrollbarEvent> events;
  final bool visible;

  // collection loaded in the `CollectionPage`, if any
  final CollectionLens? currentCollection;

  static double get height => kBottomNavigationBarHeight + AvesFloatingBar.margin.vertical;
  static const chinaHeight = 68.0;

  const new({
    super.key,
    required this.events,
    this.currentCollection,
    this.visible = true,
  });

  @override
  State<AppBottomNavBar> createState() => _AppBottomNavBarState();
}

class _AppBottomNavBarState extends State<AppBottomNavBar> {
  String? _lastRoute;

  @override
  void initState() {
    super.initState();
    _registerWidget(widget);
  }

  @override
  void didUpdateWidget(covariant AppBottomNavBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentCollection != widget.currentCollection) {
      _unregisterWidget(oldWidget);
      _registerWidget(widget);
    }
  }

  @override
  void dispose() {
    _unregisterWidget(widget);
    super.dispose();
  }

  void _registerWidget(AppBottomNavBar widget) {
    widget.currentCollection?.filterChangeNotifier.addListener(_onCollectionFilterChanged);
  }

  void _unregisterWidget(AppBottomNavBar widget) {
    widget.currentCollection?.filterChangeNotifier.removeListener(_onCollectionFilterChanged);
  }

  @override
  Widget build(BuildContext context) {
    final flavor = context.read<AppFlavor>();
    final items = context.select<Settings, List<AvesNavItem>>((v) => v.bottomNavigationActionsFor(flavor));
    if (items.length < 2) return const SizedBox();

    final currentIndex = _getCurrentIndex(context, items);

    final modernGallery = flavor == .china;
    final bar = SafeArea(
      child: modernGallery
          ? _ModernGalleryNavBar(
              items: items,
              currentIndex: currentIndex,
              onTap: (index) => _goTo(context, items, currentIndex, index),
            )
          : AvesFloatingBar(
              builder: (context, backgroundColor, child) => BottomNavigationBar(
                items: items.map((item) {
                  final label = item.getText(context);
                  return BottomNavigationBarItem(
                    icon: item.getIcon(context),
                    label: label,
                    tooltip: label,
                  );
                }).toList(),
                onTap: (index) => _goTo(context, items, currentIndex, index),
                currentIndex: currentIndex,
                type: BottomNavigationBarType.fixed,
                backgroundColor: backgroundColor,
                showSelectedLabels: false,
                showUnselectedLabels: false,
              ),
            ),
    );
    Widget child = modernGallery
        ? IgnorePointer(
            ignoring: !widget.visible,
            child: ExcludeSemantics(
              excluding: !widget.visible,
              child: AnimatedSlide(
                offset: widget.visible ? Offset.zero : const Offset(0, 1.3),
                duration: const Duration(milliseconds: 160),
                curve: Curves.easeOutCubic,
                child: AnimatedOpacity(
                  opacity: widget.visible ? 1 : 0,
                  duration: const Duration(milliseconds: 160),
                  child: bar,
                ),
              ),
            ),
          )
        : FloatingNavBar(
            scrollController: PrimaryScrollController.of(context),
            events: widget.events,
            childHeight: AppBottomNavBar.height + context.select<MediaQueryData, double>((mq) => mq.effectiveBottomPadding),
            child: bar,
          );

    final animate = context.select<Settings, bool>((v) => v.animate);
    if (animate && !modernGallery) {
      child = Hero(
        tag: 'nav-bar',
        flightShuttleBuilder: (flightContext, animation, flightDirection, fromHeroContext, toHeroContext) {
          return MediaQuery.removeViewInsets(
            context: context,
            removeBottom: true,
            child: toHeroContext.widget,
          );
        },
        child: child,
      );
    }

    return child;
  }

  void _onCollectionFilterChanged() => setState(() {});

  int _getCurrentIndex(BuildContext context, List<AvesNavItem> items) {
    // current route may be null during navigation
    final currentRoute = context.currentRouteName ?? _lastRoute;
    _lastRoute = currentRoute;

    final currentItem = items.firstWhereOrNull((item) {
      final itemRoute = item.route;
      if (currentRoute != itemRoute) return false;

      switch (itemRoute) {
        case CollectionPage.routeName:
          final currentFilters = widget.currentCollection?.filters ?? {};
          return const SetEquality().equals(currentFilters, item.filters ?? {});
        default:
          return true;
      }
    });
    final currentIndex = currentItem != null ? items.indexOf(currentItem) : 0;
    return currentIndex;
  }

  void _goTo(BuildContext context, List<AvesNavItem> items, int currentIndex, int index) {
    if (index == currentIndex) return;
    final item = items[index];
    if (context.read<AppFlavor>() == .china) {
      assert(items.first.route == CollectionPage.routeName);
      final navigator = Navigator.of(context);
      if (item.route == CollectionPage.routeName) {
        navigator.popUntil((route) => route.settings.name == CollectionPage.routeName);
      } else if (items[currentIndex].route == CollectionPage.routeName) {
        navigator.push(item.routeBuilder(context, topLevel: false));
      } else {
        navigator.pushReplacement(item.routeBuilder(context, topLevel: false));
      }
      return;
    }
    item.goTo(context, topLevel: null);
  }
}

class _ModernGalleryNavBar extends StatelessWidget {
  final List<AvesNavItem> items;
  final int currentIndex;
  final ValueChanged<int> onTap;

  const new({required this.items, required this.currentIndex, required this.onTap});

  @override
  Widget build(BuildContext context) => SizedBox(
    height: AppBottomNavBar.chinaHeight,
    child: Align(
      alignment: Alignment.bottomCenter,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: SizedBox(
          width: (MediaQuery.sizeOf(context).width - 32).clamp(0.0, 288.0),
          height: 56,
          child: ModernGallerySurface(
            onImage: true,
            liquidGlass: true,
            denseGlass: true,
            glassOpacityFactor: .9,
            borderRadius: const BorderRadius.all(Radius.circular(28)),
            padding: const EdgeInsets.all(3),
            child: Builder(
              builder: (context) {
                final theme = Theme.of(context);
                final foreground = theme.colorScheme.onSurface;
                return Row(
                  children: List.generate(items.length, (index) {
                    final selected = index == currentIndex;
                    final label = _labelFor(context, items[index]);
                    final color = foreground.withValues(alpha: selected ? 1 : .92);
                    final icon = switch (index) {
                      0 => LucideIcons.image,
                      1 => LucideIcons.usersRound,
                      _ => LucideIcons.compass,
                    };
                    return Expanded(
                      child: Semantics(
                        selected: selected,
                        button: true,
                        label: label,
                        child: InkWell(
                          borderRadius: const BorderRadius.all(Radius.circular(25)),
                          onTap: () {
                            if (!selected) HapticFeedback.selectionClick();
                            onTap(index);
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            decoration: BoxDecoration(
                              color: selected ? foreground.withValues(alpha: .13) : Colors.transparent,
                              borderRadius: const BorderRadius.all(Radius.circular(25)),
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(icon, size: 22, color: color),
                                const SizedBox(height: 1),
                                Text(
                                  label,
                                  maxLines: 1,
                                  overflow: TextOverflow.fade,
                                  softWrap: false,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: color,
                                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                                    height: 1,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                );
              },
            ),
          ),
        ),
      ),
    ),
  );

  String _labelFor(BuildContext context, AvesNavItem item) {
    if (item.route == CollectionPage.routeName && (item.filters?.isEmpty ?? true)) return context.l10n.modernGalleryPhotos;
    if (item.route == AlbumListPage.routeName) return context.l10n.modernGalleryLibrary;
    return item.getText(context);
  }
}

class NavBarPaddingSliver extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final canNavigate = context.select<ValueNotifier<AppMode>, bool>((v) => v.value.canNavigate);
    final flavor = context.read<AppFlavor>();
    final enableBottomNavigationBar = context.select<Settings, bool>((v) => v.bottomNavigationActionsFor(flavor).length >= 2);
    final chinaTrash = flavor == .china && context.read<CollectionLens>().filters.contains(TrashFilter.instance);
    final showBottomNavigationBar = canNavigate && enableBottomNavigationBar && !chinaTrash;
    return SliverToBoxAdapter(
      child: SizedBox(height: showBottomNavigationBar ? (flavor == .china ? AppBottomNavBar.chinaHeight : AppBottomNavBar.height) : 0),
    );
  }
}
