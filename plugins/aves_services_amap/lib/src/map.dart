import 'dart:async';

import 'package:aves_map/aves_map.dart';
import 'package:aves_services_platform/src/coordinate_transform.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:latlong2/latlong.dart' as ll;
import 'package:provider/provider.dart';

class const EntryAmapMap<T>({
  super.key,
  required final AvesMapController controller,
  required final Listenable clusterListenable,
  required final ValueNotifier<ZoomedBounds> boundsNotifier,
  required final TransitionBuilder decoratorBuilder,
  required final WidgetBuilder buttonPanelBuilder,
  required final MarkerClusterBuilder<T> markerClusterBuilder,
  required final MarkerWidgetBuilder<T> markerWidgetBuilder,
  required final MarkerImageReadyChecker<T> markerImageReadyChecker,
  required final ValueNotifier<ll.LatLng?>? dotLocationNotifier,
  required final ValueNotifier<List<GeoTrack>> tracksNotifier,
  required final bool privacyAccepted,
  required final UserZoomChangeCallback? onUserZoomChange,
  required final MapTapCallback? onMapTap,
  required final MarkerTapCallback<T>? onMarkerTap,
}) extends StatefulWidget {
  @override
  State<EntryAmapMap<T>> createState() => _EntryAmapMapState<T>();
}

class _EntryAmapMapState<T> extends State<EntryAmapMap<T>> {
  static const _viewType = 'app.aves/amap_view';
  static const _coordinateTransform = AmapCoordinateTransform();

  final List<StreamSubscription> _subscriptions = [];
  final Map<MarkerKey<T>, Uint8List> _markerBitmaps = {};
  Map<MarkerKey<T>, GeoEntry<T>> _geoEntryByMarkerKey = {};
  Map<String, GeoEntry<T>> _geoEntryByNativeId = {};
  Uint8List? _dotMarkerBitmap;
  _AmapViewController? _nativeController;
  Timer? _markerSyncTimer;
  bool? _lastInteractive;

  ZoomedBounds get bounds => widget.boundsNotifier.value;

  @override
  void initState() {
    super.initState();
    _registerWidget(widget);
  }

  @override
  void didUpdateWidget(covariant EntryAmapMap<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    _unregisterWidget(oldWidget);
    _registerWidget(widget);
  }

  @override
  void dispose() {
    _markerSyncTimer?.cancel();
    _unregisterWidget(widget);
    _nativeController?.dispose();
    super.dispose();
  }

  void _registerWidget(EntryAmapMap<T> widget) {
    _subscriptions.add(widget.controller.moveCommands.listen((event) => _nativeController?.moveTo(event.latLng, zoom: event.zoom)));
    _subscriptions.add(
      widget.controller.zoomCommands.listen((event) async {
        final zoom = await _nativeController?.zoomBy(event.delta);
        if (zoom != null) widget.onUserZoomChange?.call(zoom);
      }),
    );
    _subscriptions.add(widget.controller.rotationResetCommands.listen((_) => _nativeController?.resetRotation()));
    widget.clusterListenable.addListener(_updateMarkers);
    widget.dotLocationNotifier?.addListener(_syncDot);
    widget.tracksNotifier.addListener(_syncTracks);
  }

  void _unregisterWidget(EntryAmapMap<T> widget) {
    widget.clusterListenable.removeListener(_updateMarkers);
    widget.dotLocationNotifier?.removeListener(_syncDot);
    widget.tracksNotifier.removeListener(_syncTracks);
    _subscriptions
      ..forEach((subscription) => subscription.cancel())
      ..clear();
  }

  @override
  Widget build(BuildContext context) {
    final interactive = context.select<MapThemeData, bool>((value) => value.interactive);
    if (_lastInteractive != interactive) {
      _lastInteractive = interactive;
      WidgetsBinding.instance.addPostFrameCallback((_) => _nativeController?.setInteractive(interactive));
    }

    final initialCenter = bounds.projectedCenter;
    return Stack(
      children: [
        MarkerGeneratorWidget<Key>(
          markers: const [DotMarker(key: Key('amap-dot'))],
          isReadyToRender: (_) => true,
          onRendered: (_, bitmap) {
            _dotMarkerBitmap = bitmap;
            _syncDot();
          },
        ),
        MarkerGeneratorWidget<MarkerKey<T>>(
          markers: _geoEntryByMarkerKey.keys.map(widget.markerWidgetBuilder).toList(),
          isReadyToRender: widget.markerImageReadyChecker,
          onRendered: (key, bitmap) {
            if (!_geoEntryByMarkerKey.containsKey(key)) return;
            _markerBitmaps[key] = bitmap;
            _scheduleMarkerSync();
          },
        ),
        widget.decoratorBuilder(
          context,
          AndroidView(
            viewType: _viewType,
            creationParamsCodec: const StandardMessageCodec(),
            creationParams: {
              'latitudeWgs84': initialCenter.latitude,
              'longitudeWgs84': initialCenter.longitude,
              'zoom': bounds.zoom,
              'bearing': -bounds.rotation,
              'privacyAccepted': widget.privacyAccepted,
            },
            onPlatformViewCreated: _onPlatformViewCreated,
          ),
        ),
        widget.buttonPanelBuilder(context),
      ],
    );
  }

  Future<void> _onPlatformViewCreated(int viewId) async {
    final controller = _AmapViewController(
      viewId,
      onCameraIdle: _onCameraIdle,
      onMapTap: _onMapTap,
      onMarkerTap: _onMarkerTap,
    );
    _nativeController = controller;
    final camera = await controller.getCameraState();
    if (!mounted || controller != _nativeController) return;
    if (camera != null) _applyCameraState(camera, notifyIdle: true);
    await controller.setInteractive(_lastInteractive ?? true);
    _updateMarkers();
    unawaited(_syncDot());
    unawaited(_syncTracks());
  }

  void _updateMarkers() {
    if (!mounted) return;
    final updatedEntries = widget.markerClusterBuilder();
    _markerBitmaps.removeWhere((key, _) => !updatedEntries.containsKey(key));
    setState(() {
      _geoEntryByMarkerKey = updatedEntries;
      _geoEntryByNativeId = {
        for (final geoEntry in _geoEntryByMarkerKey.values)
          if (geoEntry.markerId != null) geoEntry.markerId!: geoEntry,
      };
    });
    _scheduleMarkerSync();
  }

  void _scheduleMarkerSync() {
    _markerSyncTimer?.cancel();
    _markerSyncTimer = Timer(const Duration(milliseconds: 16), _syncMarkers);
  }

  Future<void> _syncMarkers() async {
    final controller = _nativeController;
    if (controller == null) return;

    // Marker widgets are rendered to bitmaps asynchronously. Sending a
    // partially rendered batch makes the native map remove every marker that
    // is not in that batch, which causes markers to flicker or disappear after
    // panning. Keep the previous native batch until the complete replacement
    // is ready, then swap it in one operation.
    final allMarkerBitmapsReady = _geoEntryByMarkerKey.keys.every(_markerBitmaps.containsKey);
    if (!allMarkerBitmapsReady) return;

    final markers = <Map<String, Object>>[];
    _geoEntryByMarkerKey.forEach((key, geoEntry) {
      final id = geoEntry.markerId;
      final latitude = geoEntry.latitude;
      final longitude = geoEntry.longitude;
      final bitmap = _markerBitmaps[key];
      if (id != null && latitude != null && longitude != null && bitmap != null) {
        markers.add({
          'id': id,
          'latitudeWgs84': latitude,
          'longitudeWgs84': longitude,
          'bitmap': bitmap,
        });
      }
    });
    await controller.setMarkers(markers);
  }

  Future<void> _syncDot() async {
    final controller = _nativeController;
    final bitmap = _dotMarkerBitmap;
    if (controller == null || bitmap == null) return;
    await controller.setDot(widget.dotLocationNotifier?.value, bitmap);
  }

  Future<void> _syncTracks() async {
    final controller = _nativeController;
    if (controller == null) return;
    await controller.setTracks(
      widget.tracksNotifier.value
          .map(
            (track) => <String, Object>{
              'color': track.color.toARGB32(),
              'points': track.points
                  .map(
                    (point) => <String, double>{
                      'latitudeWgs84': point.latitude,
                      'longitudeWgs84': point.longitude,
                    },
                  )
                  .toList(),
            },
          )
          .toList(),
    );
  }

  void _onCameraIdle(Map<Object?, Object?> camera) {
    _applyCameraState(camera, notifyIdle: true);
    _updateMarkers();
  }

  void _applyCameraState(Map<Object?, Object?> camera, {required bool notifyIdle}) {
    final sw = _fromGcj02(camera['southwest'] as Map<Object?, Object?>?);
    final ne = _fromGcj02(camera['northeast'] as Map<Object?, Object?>?);
    final zoom = (camera['zoom'] as num?)?.toDouble();
    final bearing = (camera['bearing'] as num?)?.toDouble();
    final center = _fromGcj02(camera['center'] as Map<Object?, Object?>?);
    if (sw == null || ne == null || zoom == null || bearing == null) return;
    final updatedBounds = ZoomedBounds(
      sw: sw.toLatLng(),
      ne: ne.toLatLng(),
      zoom: zoom,
      rotation: -bearing,
    );
    widget.boundsNotifier.value = updatedBounds;
    if (notifyIdle) widget.controller.notifyIdle(updatedBounds, center: center?.toLatLng());
  }

  void _onMapTap(Map<Object?, Object?> coordinate) {
    final wgs84 = _fromGcj02(coordinate);
    if (wgs84 != null) widget.onMapTap?.call(wgs84.toLatLng());
  }

  void _onMarkerTap(String id) {
    final geoEntry = _geoEntryByNativeId[id];
    if (geoEntry != null) widget.onMarkerTap?.call(geoEntry);
  }

  Wgs84Coordinate? _fromGcj02(Map<Object?, Object?>? value) {
    final latitude = (value?['latitude'] as num?)?.toDouble();
    final longitude = (value?['longitude'] as num?)?.toDouble();
    if (latitude == null || longitude == null) return null;
    return _coordinateTransform.toWgs84(
      MapCoordinate(
        latitude: latitude,
        longitude: longitude,
        system: CoordinateSystem.gcj02,
      ),
    );
  }
}

class _AmapViewController {
  final MethodChannel _channel;
  final void Function(Map<Object?, Object?> camera) onCameraIdle;
  final void Function(Map<Object?, Object?> coordinate) onMapTap;
  final void Function(String id) onMarkerTap;

  // ignore: unnecessary_type_name_in_constructor
  _AmapViewController(
    int viewId, {
    required this.onCameraIdle,
    required this.onMapTap,
    required this.onMarkerTap,
  }) : _channel = MethodChannel('app.aves/amap_view_$viewId') {
    _channel.setMethodCallHandler(_handleMethodCall);
  }

  Future<void> _handleMethodCall(MethodCall call) async {
    switch (call.method) {
      case 'onCameraIdle':
        onCameraIdle((call.arguments as Map).cast<Object?, Object?>());
      case 'onMapTap':
        onMapTap((call.arguments as Map).cast<Object?, Object?>());
      case 'onMarkerTap':
        onMarkerTap(call.arguments as String);
    }
  }

  Future<Map<Object?, Object?>?> getCameraState() async {
    final value = await _channel.invokeMethod<Map<Object?, Object?>>('getCameraState');
    return value;
  }

  Future<void> moveTo(ll.LatLng coordinate, {double? zoom}) {
    final arguments = <String, Object>{
      'latitudeWgs84': coordinate.latitude,
      'longitudeWgs84': coordinate.longitude,
    };
    if (zoom != null) arguments['zoom'] = zoom;
    return _channel.invokeMethod<void>('moveTo', arguments);
  }

  Future<double?> zoomBy(double delta) async => (await _channel.invokeMethod<num>('zoomBy', delta))?.toDouble();

  Future<void> resetRotation() => _channel.invokeMethod<void>('resetRotation');

  Future<void> setInteractive(bool interactive) => _channel.invokeMethod<void>('setInteractive', interactive);

  Future<void> setMarkers(List<Map<String, Object>> markers) => _channel.invokeMethod<void>('setMarkers', markers);

  Future<void> setDot(ll.LatLng? coordinate, Uint8List bitmap) => _channel.invokeMethod<void>('setDot', {
    if (coordinate != null) 'latitudeWgs84': coordinate.latitude,
    if (coordinate != null) 'longitudeWgs84': coordinate.longitude,
    'bitmap': bitmap,
  });

  Future<void> setTracks(List<Map<String, Object>> tracks) => _channel.invokeMethod<void>('setTracks', tracks);

  void dispose() {
    _channel.setMethodCallHandler(null);
  }
}
