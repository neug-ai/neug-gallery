import 'package:aves/model/entry/entry.dart';
import 'package:aves/model/metadata/address.dart';
import 'package:aves/model/metadata/catalog.dart';
import 'package:aves/model/source/events.dart';
import 'package:aves/model/source/gallery_photos.dart';
import 'package:aves/services/location/photon_location_service.dart';
import 'package:aves_map/aves_map.dart';
import 'package:event_bus/event_bus.dart';
import 'package:flutter/services.dart';

const iosPhotos = MethodChannel('aves/ios/photos');

class IosLibrary implements GalleryPhotos {
  @override
  final eventBus = EventBus();

  @override
  Set<AvesEntry> visibleEntries = const {};
  @override
  List<AvesEntry> sortedEntriesByDate = const [];

  void replace(List<AvesEntry> entries) {
    sortedEntriesByDate = List.unmodifiable(entries);
    visibleEntries = Set.unmodifiable(entries);
    eventBus.fire(const FilterVisibilityChangedEvent());
  }

  static Future<List<AvesEntry>> list() async {
    final rows = await iosPhotos.invokeListMethod<Object?>('list');
    return [for (final row in rows!) fromAsset(row! as Map)];
  }

  static AvesEntry fromAsset(Map row) {
    final entry = AvesEntry.fromMap(row);
    entry.catalogMetadata = CatalogMetadata(
      id: entry.id,
      isMotionPhoto: row['live'] == true,
      latitude: (row['latitude'] as num?)?.toDouble(),
      longitude: (row['longitude'] as num?)?.toDouble(),
      dateMillis: entry.sourceDateTakenMillis,
    );
    return entry;
  }

  static Future<Uint8List?> preview(AvesEntry entry, int pixels, {bool png = false}) => iosPhotos.invokeMethod<Uint8List>('image', {'uri': entry.uri, 'pixels': pixels, if (png) 'png': true});

  PhotonLocationService? _fallback;
  bool get usePhoton => _fallback != null;

  void setPhoton(PhotonLocationService? service) {
    _fallback?.dispose();
    _fallback = service;
  }

  Future<void> resolve(AvesEntry entry) async {
    if (!entry.hasGps || entry.addressDetails?.place != null) return;
    final address = await iosPhotos.invokeMapMethod<String, dynamic>('address', {'uri': entry.uri});
    if (address != null) entry.addressDetails = AddressDetails.fromMap({...address, 'id': entry.id});
    final service = _fallback;
    if (service == null || entry.addressDetails?.place != null) return;
    final metadata = entry.catalogMetadata!;
    final places = await service.reverseGeocode(
      coordinate: Wgs84Coordinate(metadata.latitude!, metadata.longitude!),
      languageTag: 'zh-CN',
      privacyAccepted: true,
    );
    if (places.isEmpty || service != _fallback) return;
    entry.addressDetails = AddressDetails.fromPhoton(entry.id, places.first, previous: entry.addressDetails);
  }
}
