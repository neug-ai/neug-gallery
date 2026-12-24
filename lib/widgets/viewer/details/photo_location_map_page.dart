import 'package:aves/model/entry/entry.dart';
import 'package:aves/model/entry/extensions/location.dart';
import 'package:aves/model/settings/settings.dart';
import 'package:aves/theme/durations.dart';
import 'package:aves/widgets/common/basic/scaffold.dart';
import 'package:aves/widgets/common/map/geo_map.dart';
import 'package:aves/widgets/common/providers/map_theme_provider.dart';
import 'package:aves_map/aves_map.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

/// Lightweight, read-only map for the location of a single photo.
///
/// This deliberately does not use the collection [MapPage]: the China gallery
/// only needs an interactive preview and should not expose clustering, region
/// collections, search, or the global map navigation flow.
class PhotoLocationMapPage extends StatefulWidget {
  static const routeName = '/viewer/photo_location_map';

  final AvesEntry entry;

  const new({
    super.key,
    required this.entry,
  });

  @override
  State<PhotoLocationMapPage> createState() => _PhotoLocationMapPageState();
}

class _PhotoLocationMapPageState extends State<PhotoLocationMapPage> {
  final AvesMapController _mapController = AvesMapController();
  late final ValueNotifier<bool> _isPageAnimatingNotifier;

  @override
  void initState() {
    super.initState();

    final delayHeavyMap = settings.mapStyle?.isHeavy ?? false;
    _isPageAnimatingNotifier = ValueNotifier(delayHeavyMap);
    if (delayHeavyMap) {
      Future.delayed(ADurations.pageTransitionLoose * timeDilation).then((_) {
        if (!mounted) return;
        _isPageAnimatingNotifier.value = false;
      });
    }
  }

  @override
  void dispose() {
    _mapController.dispose();
    _isPageAnimatingNotifier.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final location = widget.entry.latLng;
    return AvesScaffold(
      body: SafeArea(
        top: false,
        left: false,
        right: false,
        child: location == null
            ? const SizedBox()
            : MapTheme(
                interactive: true,
                showCoordinateFilter: false,
                navigationButton: MapNavigationButton.back,
                attributionPadding: const EdgeInsets.symmetric(horizontal: 8),
                child: GeoMap(
                  controller: _mapController,
                  entries: [widget.entry],
                  availableSize: MediaQuery.sizeOf(context),
                  initialCenter: location,
                  initialZoom: settings.infoMapZoom,
                  isAnimatingNotifier: _isPageAnimatingNotifier,
                  onUserZoomChange: (zoom) => settings.infoMapZoom = zoom.roundToDouble(),
                ),
              ),
      ),
      resizeToAvoidBottomInset: false,
    );
  }
}
