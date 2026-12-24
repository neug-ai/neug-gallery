import 'dart:async';

import 'package:aves/model/device.dart';
import 'package:aves/model/settings/enums/coordinate_format.dart';
import 'package:aves/model/settings/settings.dart';
import 'package:aves/model/source/collection_lens.dart';
import 'package:aves/services/common/services.dart';
import 'package:aves/services/location/photon_location_service.dart';
import 'package:aves/theme/durations.dart';
import 'package:aves/theme/text.dart';
import 'package:aves/utils/debouncer.dart';
import 'package:aves/view/src/settings/enums.dart';
import 'package:aves/widgets/common/basic/query_bar.dart';
import 'package:aves/widgets/common/basic/scaffold.dart';
import 'package:aves/widgets/common/action_mixins/feedback.dart';
import 'package:aves/widgets/common/extensions/build_context.dart';
import 'package:aves/widgets/common/identity/buttons/outlined_button.dart';
import 'package:aves/widgets/common/map/geo_map.dart';
import 'package:aves/widgets/common/providers/map_theme_provider.dart';
import 'package:aves_map/aves_map.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:permission_handler/permission_handler.dart';

class LocationPickPage extends StatelessWidget {
  static const routeName = '/location_pick';

  final CollectionLens? collection;
  final LatLng? initialLocation;

  const new({
    super.key,
    required this.collection,
    required this.initialLocation,
  });

  @override
  Widget build(BuildContext context) {
    return AvesScaffold(
      body: SafeArea(
        left: false,
        top: false,
        right: false,
        bottom: true,
        child: _Content(
          collection: collection,
          initialLocation: initialLocation,
        ),
      ),
    );
  }
}

class _Content extends StatefulWidget {
  final CollectionLens? collection;
  final LatLng? initialLocation;

  const new({
    required this.collection,
    required this.initialLocation,
  });

  @override
  State<_Content> createState() => _ContentState();
}

class _ContentState extends State<_Content> with SingleTickerProviderStateMixin, FeedbackMixin {
  final Set<StreamSubscription> _subscriptions = {};
  final AvesMapController _mapController = AvesMapController();
  late final ValueNotifier<bool> _isPageAnimatingNotifier;
  final ValueNotifier<LatLng?> _dotLocationNotifier = ValueNotifier(null), _infoLocationNotifier = ValueNotifier(null);
  final ValueNotifier<String> _searchQueryNotifier = ValueNotifier('');
  final ValueNotifier<List<PlaceResult>> _searchResultsNotifier = ValueNotifier(const []);
  final ValueNotifier<String?> _searchErrorNotifier = ValueNotifier(null);
  final ValueNotifier<bool> _isSearchingNotifier = ValueNotifier(false);
  final ValueNotifier<bool> _isLocatingNotifier = ValueNotifier(false);
  final Debouncer _infoDebouncer = Debouncer(delay: ADurations.mapInfoDebounceDelay);
  late final PhotonLocationService _photonService;
  EntryMapStyle _mapStyle = EntryMapStyles.amapNormal;
  int _searchGeneration = 0;

  CollectionLens? get openingCollection => widget.collection;

  @override
  void initState() {
    super.initState();

    _photonService = PhotonLocationService(userAgent: device.userAgent);

    if (_mapStyle.isHeavy) {
      _isPageAnimatingNotifier = ValueNotifier(true);
      Future.delayed(ADurations.pageTransitionLoose * timeDilation).then((_) {
        if (!mounted) return;
        _isPageAnimatingNotifier.value = false;
      });
    } else {
      _isPageAnimatingNotifier = ValueNotifier(false);
    }

    _dotLocationNotifier.addListener(_updateLocationInfo);
    _searchQueryNotifier.addListener(_onSearchQueryChanged);

    _dotLocationNotifier.value = widget.initialLocation;
    _infoLocationNotifier.value = widget.initialLocation;

    _subscriptions.add(_mapController.idleUpdates.listen((event) => _onIdle(event.center)));
  }

  @override
  void dispose() {
    _subscriptions
      ..forEach((sub) => sub.cancel())
      ..clear();
    _mapController.dispose();
    _isPageAnimatingNotifier.dispose();
    _dotLocationNotifier.dispose();
    _infoLocationNotifier.dispose();
    _searchQueryNotifier.dispose();
    _searchResultsNotifier.dispose();
    _searchErrorNotifier.dispose();
    _isSearchingNotifier.dispose();
    _isLocatingNotifier.dispose();
    _infoDebouncer.cancel();
    _photonService.dispose();
    // provided collection should be a new instance specifically created
    // for the `LocationPickPage` widget, so it can be safely disposed here
    widget.collection?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(
          child: Stack(
            children: [
              Positioned.fill(child: _buildMap()),
              const Positioned.fill(
                child: IgnorePointer(
                  child: Center(child: _MapCrosshair()),
                ),
              ),
              _buildSearchBar(),
              _buildSearchResults(),
              _buildSearchError(),
              _buildMapStyleButton(),
            ],
          ),
        ),
        Column(
          mainAxisSize: .min,
          children: [
            const SizedBox(height: 8),
            const Divider(height: 0),
            SafeArea(
              top: false,
              bottom: false,
              child: _LocationInfo(
                locationNotifier: _infoLocationNotifier,
                mapStyle: _mapStyle,
                photonService: _photonService,
              ),
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Row(
                children: [
                  if (mobileServices.supportsCurrentLocation) ...[
                    Expanded(child: _buildCurrentLocationButton()),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: FilledButton(
                      onPressed: () => Navigator.maybeOf(context)?.pop<LatLng>(_dotLocationNotifier.value),
                      child: Text(context.l10n.locationPickerUseThisLocationButton),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildCurrentLocationButton() {
    return ValueListenableBuilder<bool>(
      valueListenable: _isLocatingNotifier,
      builder: (context, isLocating, child) {
        return AvesOutlinedButton(
          icon: isLocating
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(LucideIcons.locateFixed),
          label: context.l10n.locationPickerUseCurrentLocationButton,
          onPressed: isLocating ? null : _useCurrentLocation,
        );
      },
    );
  }

  Future<void> _useCurrentLocation() async {
    _isLocatingNotifier.value = true;
    try {
      final permission = await Permission.locationWhenInUse.request();
      if (!permission.isGranted) {
        if (mounted) {
          showFeedback(context, FeedbackType.warn, context.l10n.locationPickerLocationPermissionDenied);
        }
        return;
      }

      final coordinate = await mobileServices.getCurrentLocation(
        privacyAccepted: settings.hasAcceptedTerms,
      );
      if (!mounted) return;
      if (coordinate == null) {
        showFeedback(context, FeedbackType.warn, context.l10n.locationPickerCurrentLocationUnavailable);
        return;
      }
      _setLocation(coordinate.toLatLng(), zoom: 17);
    } finally {
      if (mounted) _isLocatingNotifier.value = false;
    }
  }

  Widget _buildMap() {
    return MapTheme(
      interactive: true,
      showCoordinateFilter: false,
      navigationButton: MapNavigationButton.back,
      attributionPadding: const EdgeInsets.symmetric(horizontal: 8),
      child: GeoMap(
        controller: _mapController,
        collection: openingCollection,
        entries: openingCollection == null ? const [] : null,
        availableSize: MediaQuery.sizeOf(context),
        initialCenter: _dotLocationNotifier.value ?? widget.initialLocation,
        isAnimatingNotifier: _isPageAnimatingNotifier,
        mapStyleOverride: _mapStyle,
        dotLocationNotifier: null,
        onMapTap: _setLocation,
        onMarkerTap: (location, entry) => _setLocation(location),
      ),
    );
  }

  Widget _buildSearchBar() {
    return SafeArea(
      bottom: false,
      child: Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: const EdgeInsets.only(left: 72, top: 8, right: 72),
          child: Material(
            elevation: 3,
            color: Theme.of(context).colorScheme.surface,
            borderRadius: const BorderRadius.all(Radius.circular(28)),
            clipBehavior: Clip.antiAlias,
            child: SizedBox(
              height: QueryBar.getPreferredHeight(MediaQuery.textScalerOf(context)),
              child: QueryBar(
                key: ValueKey(_mapStyle.key),
                queryNotifier: _searchQueryNotifier,
                icon: LucideIcons.search,
                hintText: context.l10n.locationPickerSearchFieldHint,
                debounceDelay: const Duration(milliseconds: 650),
                notifyOnChanged: _mapStyle == EntryMapStyles.amapNormal,
                showSubmitButton: _mapStyle == EntryMapStyles.osmHot,
                onSubmitted: _mapStyle == EntryMapStyles.osmHot ? (_) => _searchPlaces() : null,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMapStyleButton() {
    final padding = MediaQuery.paddingOf(context);
    return PositionedDirectional(
      top: padding.top + 8,
      end: 8,
      child: Material(
        elevation: 3,
        color: Theme.of(context).colorScheme.surface,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: PopupMenuButton<EntryMapStyle>(
          initialValue: _mapStyle,
          icon: const Icon(LucideIcons.layers),
          tooltip: context.l10n.mapStyleTooltip,
          onSelected: _switchMapStyle,
          itemBuilder: (context) => [
            for (final style in const [EntryMapStyles.amapNormal, EntryMapStyles.osmHot])
              CheckedPopupMenuItem<EntryMapStyle>(
                value: style,
                checked: style == _mapStyle,
                child: Text(style.getName(context)),
              ),
          ],
        ),
      ),
    );
  }

  void _switchMapStyle(EntryMapStyle style) {
    if (style == _mapStyle) return;

    final center = _mapController.idleCenter ?? _dotLocationNotifier.value ?? widget.initialLocation;
    final zoom = _mapController.idleBounds?.zoom;
    ++_searchGeneration;
    _searchQueryNotifier.value = '';
    _searchResultsNotifier.value = const [];
    _searchErrorNotifier.value = null;
    _isSearchingNotifier.value = false;
    setState(() => _mapStyle = style);

    if (center != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _mapController.moveTo(center, zoom: zoom);
      });
    }
  }

  Widget _buildSearchResults() {
    final top = MediaQuery.paddingOf(context).top + 72;
    return Positioned(
      left: 72,
      top: top,
      right: 72,
      child: ValueListenableBuilder<bool>(
        valueListenable: _isSearchingNotifier,
        builder: (context, isSearching, child) {
          return ValueListenableBuilder<List<PlaceResult>>(
            valueListenable: _searchResultsNotifier,
            builder: (context, places, child) {
              if (!isSearching && places.isEmpty) return const SizedBox();
              return Material(
                elevation: 4,
                color: Theme.of(context).colorScheme.surface,
                borderRadius: const BorderRadius.all(Radius.circular(20)),
                clipBehavior: Clip.antiAlias,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 360),
                  child: isSearching && places.isEmpty
                      ? const Padding(
                          padding: EdgeInsets.all(20),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          shrinkWrap: true,
                          itemCount: places.length,
                          separatorBuilder: (context, index) => const Divider(height: 1, indent: 56),
                          itemBuilder: (context, index) {
                            final place = places[index];
                            final fallbackAddress = [place.province, place.city, place.district].whereType<String>().where((part) => part.isNotEmpty).join(' ');
                            return ListTile(
                              leading: const Icon(LucideIcons.mapPin),
                              title: Text(place.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                              subtitle: Text(
                                place.address.isNotEmpty ? place.address : fallbackAddress,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              onTap: () => _selectPlace(place),
                            );
                          },
                        ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildSearchError() => Positioned(
    left: 72,
    top: MediaQuery.paddingOf(context).top + 72,
    right: 72,
    child: ValueListenableBuilder<String?>(
      valueListenable: _searchErrorNotifier,
      builder: (context, message, _) => message == null
          ? const SizedBox.shrink()
          : Material(
              elevation: 4,
              color: Theme.of(context).colorScheme.surface,
              borderRadius: BorderRadius.circular(20),
              child: Padding(padding: const EdgeInsets.all(16), child: Text(message)),
            ),
    ),
  );

  Future<void> _searchPlaces() async {
    final query = _searchQueryNotifier.value.trim();
    final generation = ++_searchGeneration;
    if (query.length < 2) {
      _isSearchingNotifier.value = false;
      _searchResultsNotifier.value = const [];
      return;
    }

    _isSearchingNotifier.value = true;
    List<PlaceResult> places = const [];
    try {
      final languageTag = settings.avesLocale.languageTag;
      final near = _dotLocationNotifier.value ?? widget.initialLocation;
      places = _mapStyle == EntryMapStyles.osmHot
          ? await _photonService.searchPlaces(
              query: query,
              languageTag: languageTag,
              privacyAccepted: settings.hasAcceptedTerms,
            )
          : await mobileServices.searchPlaces(
              query: query,
              near: near == null ? null : Wgs84Coordinate.fromLatLng(near),
              languageTag: languageTag,
              privacyAccepted: settings.hasAcceptedTerms,
            );
      if (mounted && generation == _searchGeneration && places.isEmpty) _searchErrorNotifier.value = '没有找到地点，请试试更短的店名或“店名，城市”。';
    } on PlatformException catch (error) {
      debugPrint('$runtimeType failed to search places for query=$query: $error');
      if (mounted && generation == _searchGeneration) {
        _searchErrorNotifier.value = error.code == 'AMAP_POI_ERROR' && error.details?.toString() == '1008'
            ? '高德搜索不可用：当前安装包的包名或签名与高德 Key 不匹配'
            : '地点搜索失败，请稍后重试';
      }
    } catch (error) {
      debugPrint('$runtimeType failed to search places for query=$query: $error');
      if (mounted && generation == _searchGeneration) _searchErrorNotifier.value = '地点搜索失败，请稍后重试';
    } finally {
      if (mounted && generation == _searchGeneration) {
        _searchResultsNotifier.value = places;
        _isSearchingNotifier.value = false;
      }
    }
  }

  void _onSearchQueryChanged() {
    _searchErrorNotifier.value = null;
    if (_mapStyle == EntryMapStyles.osmHot) {
      if (_searchQueryNotifier.value.isEmpty) {
        ++_searchGeneration;
        _isSearchingNotifier.value = false;
        _searchResultsNotifier.value = const [];
      }
      return;
    }
    _searchPlaces();
  }

  void _selectPlace(PlaceResult place) {
    FocusManager.instance.primaryFocus?.unfocus();
    _searchResultsNotifier.value = const [];
    _setLocation(place.coordinate.toLatLng(), zoom: 16);
  }

  void _setLocation(LatLng location, {double? zoom}) {
    _dotLocationNotifier.value = location;
    _mapController.moveTo(location, zoom: zoom);
  }

  void _onIdle(LatLng center) {
    _dotLocationNotifier.value = center;
  }

  void _updateLocationInfo() {
    final selectedLocation = _dotLocationNotifier.value;
    if (_infoLocationNotifier.value == null || selectedLocation == null) {
      _infoLocationNotifier.value = selectedLocation;
    } else {
      _infoDebouncer(() => _infoLocationNotifier.value = selectedLocation);
    }
  }
}

class _MapCrosshair extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface.withValues(alpha: .9),
        shape: BoxShape.circle,
        boxShadow: const [BoxShadow(blurRadius: 6, color: Color(0x33000000))],
      ),
      child: const SizedBox.square(
        dimension: 36,
        child: Icon(LucideIcons.plus, size: 24),
      ),
    );
  }
}

class _LocationInfo extends StatelessWidget {
  final ValueNotifier<LatLng?> locationNotifier;
  final EntryMapStyle mapStyle;
  final PhotonLocationService photonService;

  static const double iconPadding = 8.0;
  static const double _interRowPadding = 2.0;

  const new({
    required this.locationNotifier,
    required this.mapStyle,
    required this.photonService,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<LatLng?>(
      valueListenable: locationNotifier,
      builder: (context, location, child) {
        final isPortrait = MediaQuery.orientationOf(context) == Orientation.portrait;
        final content = isPortrait
            ? [
                Expanded(
                  child: Column(
                    mainAxisSize: .min,
                    crossAxisAlignment: .start,
                    children: [
                      _AddressRow(
                        location: location,
                        mapStyle: mapStyle,
                        photonService: photonService,
                      ),
                      const SizedBox(height: _interRowPadding),
                      _CoordinateRow(location: location),
                    ],
                  ),
                ),
              ]
            : [
                _CoordinateRow(location: location),
                Expanded(
                  child: _AddressRow(
                    location: location,
                    mapStyle: mapStyle,
                    photonService: photonService,
                  ),
                ),
              ];

        return Opacity(
          opacity: location != null ? 1 : 0,
          child: Row(
            mainAxisSize: .min,
            children: [
              const SizedBox(width: iconPadding),
              const DotMarker(),
              ...content,
            ],
          ),
        );
      },
    );
  }

  static double getIconSize(BuildContext context) {
    final textScaler = MediaQuery.textScalerOf(context);
    return textScaler.scale(16);
  }
}

class _AddressRow extends StatefulWidget {
  final LatLng? location;
  final EntryMapStyle mapStyle;
  final PhotonLocationService photonService;

  const new({
    required this.location,
    required this.mapStyle,
    required this.photonService,
  });

  @override
  State<_AddressRow> createState() => _AddressRowState();
}

class _AddressRowState extends State<_AddressRow> {
  final ValueNotifier<({String? addressLine, bool isLoading})> _addressNotifier = ValueNotifier((addressLine: null, isLoading: false));
  int _addressGeneration = 0;

  @override
  void initState() {
    super.initState();
    _updateAddress();
  }

  @override
  void didUpdateWidget(covariant _AddressRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.location != widget.location || oldWidget.mapStyle != widget.mapStyle) {
      _updateAddress();
    }
  }

  @override
  void dispose() {
    _addressNotifier.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final textScaler = MediaQuery.textScalerOf(context);
    return Row(
      mainAxisSize: .min,
      children: [
        const SizedBox(width: _LocationInfo.iconPadding),
        Icon(LucideIcons.mapPin, size: _LocationInfo.getIconSize(context)),
        const SizedBox(width: _LocationInfo.iconPadding),
        Expanded(
          child: Container(
            alignment: AlignmentDirectional.centerStart,
            // addresses can include non-latin scripts with inconsistent line height,
            // which is especially an issue for relayout/painting of heavy Google map,
            // so we give extra height to give breathing room to the text and stabilize layout
            height: textScaler.scale(Theme.of(context).textTheme.bodyMedium!.fontSize!) * 2,
            child: ValueListenableBuilder<({String? addressLine, bool isLoading})>(
              valueListenable: _addressNotifier,
              builder: (context, address, child) {
                if (address.isLoading) {
                  return const SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  );
                }
                return Text(
                  address.addressLine ?? AText.valueNotAvailable,
                  softWrap: false,
                  overflow: TextOverflow.fade,
                  maxLines: 1,
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _updateAddress() async {
    final location = widget.location;
    final generation = ++_addressGeneration;
    _addressNotifier.value = (addressLine: null, isLoading: location != null);
    if (location == null) return;

    String? addressLine;
    try {
      addressLine = await _getAddressLine(location);
    } catch (error) {
      debugPrint('$runtimeType failed to reverse geocode $location: $error');
    }
    if (!mounted || generation != _addressGeneration) return;
    if (location == widget.location) {
      _addressNotifier.value = (addressLine: addressLine, isLoading: false);
    }
  }

  Future<String?> _getAddressLine(LatLng? location) async {
    if (location == null || !await availability.isConnected) return null;

    if (settings.hasAcceptedTerms) {
      final coordinate = Wgs84Coordinate.fromLatLng(location);
      final languageTag = settings.avesLocale.languageTag;
      final isOsm = widget.mapStyle == EntryMapStyles.osmHot;
      final addresses = isOsm
          ? await widget.photonService.reverseGeocode(
              coordinate: coordinate,
              languageTag: languageTag,
              privacyAccepted: true,
            )
          : await mobileServices.reverseGeocode(
              coordinate: coordinate,
              languageTag: languageTag,
              privacyAccepted: true,
            );
      if (addresses.isNotEmpty) return addresses.first.addressLine;
      if (isOsm) return null;
    }

    if (await availability.canLocatePlaces) {
      final addresses = await geocodingService.getAddress(location, settings.avesLocale);
      if (addresses.isNotEmpty) {
        final address = addresses.first;
        return address.addressLine;
      }
    }
    return null;
  }
}

class _CoordinateRow extends StatelessWidget {
  final LatLng? location;

  const new({
    required this.location,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const SizedBox(width: _LocationInfo.iconPadding),
        Icon(LucideIcons.scan, size: _LocationInfo.getIconSize(context)),
        const SizedBox(width: _LocationInfo.iconPadding),
        Expanded(
          child: Text(
            location != null ? settings.coordinateFormat.format(context, location!) : AText.valueNotAvailable,
            softWrap: false,
            overflow: TextOverflow.fade,
            maxLines: 1,
          ),
        ),
      ],
    );
  }
}
