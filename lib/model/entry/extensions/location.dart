import 'dart:async';

import 'package:aves/geo/countries.dart';
import 'package:aves/model/device.dart';
import 'package:aves/model/entry/entry.dart';
import 'package:aves/model/metadata/address.dart';
import 'package:aves/model/settings/settings.dart';
import 'package:aves/services/common/service_policy.dart';
import 'package:aves/services/common/services.dart';
import 'package:aves/services/geocoding_service.dart';
import 'package:aves/services/location/photon_location_service.dart';
import 'package:aves/locale/aves_locale.dart';
import 'package:country_code/country_code.dart';
import 'package:flutter/foundation.dart';
import 'package:aves_map/aves_map.dart';
import 'package:latlong2/latlong.dart';

extension ExtraAvesEntryLocation on AvesEntry {
  static final _invalidLocalityPattern = RegExp(r'^[-+\dA-Z]+$');
  static final Map<AvesEntry, _PendingAddressLineRequest> _pendingAddressLineRequests = Map.identity();
  static final Map<AvesEntry, Future<void>> _pendingAddressCacheWrites = Map.identity();
  static final PhotonLocationService _photonService = PhotonLocationService(userAgent: device.userAgent);

  LatLng? get latLng => hasGps ? LatLng(catalogMetadata!.latitude!, catalogMetadata!.longitude!) : null;

  Future<void> locate({
    required bool background,
    required bool force,
    required AvesLocale geocoderLocale,
  }) async {
    if (hasGps) {
      await _locateCountry(force: force);
      if (await availability.canLocatePlaces) {
        await locatePlace(background: background, force: force, geocoderLocale: geocoderLocale);
      }
    } else {
      addressDetails = null;
    }
  }

  // quick reverse geocoding to find the country, using an offline asset
  Future<void> _locateCountry({required bool force}) async {
    if (!hasGps || (hasAddress && !force)) return;
    final countryCode = await countryTopology.countryCode(latLng!);
    setCountry(countryCode);
  }

  void setCountry(CountryCode? countryCode) {
    if (hasFineAddress || countryCode == null) return;
    addressDetails = AddressDetails(
      id: id,
      countryCode: countryCode.alpha2,
      countryName: countryCode.alpha3,
    );
  }

  // full reverse geocoding, requiring Play Services and some connectivity
  Future<void> locatePlace({required bool background, required bool force, required AvesLocale geocoderLocale}) async {
    if (!hasGps || (hasFineAddress && !force)) return;
    try {
      Future<List<Address>> call() => geocodingService.getAddress(latLng!, geocoderLocale);
      final addresses = await (background
          ? servicePolicy.call(
              call,
              priority: ServiceCallPriority.getLocation,
            )
          : call());
      if (addresses.isNotEmpty) {
        final v = addresses.first;
        var locality = v.locality ?? v.subLocality ?? v.featureName;
        if (locality == null || _invalidLocalityPattern.hasMatch(locality) || {v.subThoroughfare, v.countryName}.contains(locality)) {
          locality = v.subAdminArea;
        }
        final _addressDetails = AddressDetails(
          id: id,
          addressLine: v.addressLine,
          countryCode: v.countryCode?.toUpperCase(),
          countryName: v.countryName,
          adminArea: v.adminArea,
          locality: locality,
        );
        if (_addressDetails.isValid) {
          addressDetails = _addressDetails;
        } else {
          // broken geocoder, discard result
          unawaited(reportService.recordError('Failed to get valid address details for latLng=$latLng, address=$v'));
        }
      }
    } catch (error, stack) {
      debugPrint('$runtimeType locate failed for entry=$this coordinates=$latLng error=$error\n$stack');
    }
  }

  Future<String?> findAddressLine({
    required AvesLocale geocoderLocale,
    bool usePhotonFallback = false,
    PhotonLocationService? photonService,
  }) {
    if (!hasGps) return SynchronousFuture(null);

    final cachedAddressLine = _nonEmpty(addressDetails?.addressLine);
    if (cachedAddressLine != null) return SynchronousFuture(cachedAddressLine);

    final requestLocation = latLng!;
    final requestAddressRevision = addressRevision;
    final pendingRequest = _pendingAddressLineRequests[this];
    if (pendingRequest != null && pendingRequest.addressRevision == requestAddressRevision && pendingRequest.usePhotonFallback == usePhotonFallback && _sameCoordinates(pendingRequest.location, requestLocation)) {
      return pendingRequest.future;
    }

    late final _PendingAddressLineRequest requestDetails;
    late final Future<String?> request;
    request =
        _resolveAddressLine(
          geocoderLocale: geocoderLocale,
          requestLocation: requestLocation,
          requestAddressRevision: requestAddressRevision,
          usePhotonFallback: usePhotonFallback,
          photonService: photonService,
        ).whenComplete(() {
          if (identical(_pendingAddressLineRequests[this], requestDetails)) {
            _pendingAddressLineRequests.remove(this);
          }
        });
    requestDetails = _PendingAddressLineRequest(
      location: requestLocation,
      addressRevision: requestAddressRevision,
      usePhotonFallback: usePhotonFallback,
      future: request,
    );
    _pendingAddressLineRequests[this] = requestDetails;
    return request;
  }

  Future<String?> _resolveAddressLine({
    required AvesLocale geocoderLocale,
    required LatLng requestLocation,
    required int requestAddressRevision,
    required bool usePhotonFallback,
    required PhotonLocationService? photonService,
  }) async {
    final privacyAccepted = settings.hasAcceptedTerms;
    final coordinate = Wgs84Coordinate.fromLatLng(requestLocation);
    if (privacyAccepted && await availability.isConnected) {
      if (mobileServices.supportsReverseGeocoding) {
        try {
          final addresses = await mobileServices.reverseGeocode(
            coordinate: coordinate,
            languageTag: geocoderLocale.languageTag,
            privacyAccepted: true,
          );
          final result = await _acceptMapAddresses(
            addresses,
            requestLocation: requestLocation,
            requestAddressRevision: requestAddressRevision,
          );
          if (result.handled) return result.addressLine;
        } catch (error, stack) {
          debugPrint('$runtimeType AMap reverse geocoding failed for entry=$this coordinates=$requestLocation error=$error\n$stack');
        }
      }

      if (usePhotonFallback) {
        final photonAddresses = await (photonService ?? _photonService).reverseGeocode(
          coordinate: coordinate,
          languageTag: geocoderLocale.languageTag,
          privacyAccepted: true,
        );
        final photonResult = await _acceptMapAddresses(
          photonAddresses,
          fromPhoton: true,
          requestLocation: requestLocation,
          requestAddressRevision: requestAddressRevision,
        );
        if (photonResult.handled) return photonResult.addressLine;
      }
    }

    if (await availability.canLocatePlaces) {
      try {
        final addresses = await geocodingService.getAddress(requestLocation, geocoderLocale);
        if (addresses.isNotEmpty) {
          final resolved = _fromPlatformAddress(addresses.first);
          final cached = await _cacheAddress(
            resolved,
            requestLocation: requestLocation,
            requestAddressRevision: requestAddressRevision,
          );
          if (!_isAddressRequestCurrent(requestLocation, requestAddressRevision)) return _shortAddressOrNull;
          return cached ? resolved.addressLine ?? _shortAddressOrNull : resolved.addressLine ?? _shortAddressOrNull;
        }
      } catch (error, stack) {
        debugPrint('$runtimeType platform reverse geocoding failed for entry=$this coordinates=$requestLocation error=$error\n$stack');
      }
    }
    return _shortAddressOrNull;
  }

  Future<({bool handled, String? addressLine})> _acceptMapAddresses(
    List<MapAddress> addresses, {
    bool fromPhoton = false,
    required LatLng requestLocation,
    required int requestAddressRevision,
  }) async {
    if (!_isAddressRequestCurrent(requestLocation, requestAddressRevision)) {
      return (handled: true, addressLine: _shortAddressOrNull);
    }
    if (addresses.isEmpty) return (handled: false, addressLine: null);

    final resolved = fromPhoton ? AddressDetails.fromPhoton(id, addresses.first, previous: addressDetails) : _fromMapAddress(addresses.first);
    final addressLine = _nonEmpty(resolved.addressLine);
    if (addressLine == null) return (handled: false, addressLine: null);

    final cached = await _cacheAddress(
      resolved,
      requestLocation: requestLocation,
      requestAddressRevision: requestAddressRevision,
    );
    if (cached) return (handled: true, addressLine: resolved.addressLine ?? _shortAddressOrNull);
    if (!_isAddressRequestCurrent(requestLocation, requestAddressRevision)) {
      return (handled: true, addressLine: _shortAddressOrNull);
    }
    // A valid provider response is still useful for this view when a local
    // database write fails. The next view can retry persistence.
    return (handled: true, addressLine: addressLine);
  }

  AddressDetails _fromMapAddress(MapAddress address) {
    final previousAddress = addressDetails;
    final adminArea = _firstNonEmpty([address.city, address.province]);
    final locality = _firstNonEmpty([
      address.district,
      address.township,
      if (address.city != adminArea) address.city,
      if (address.province != adminArea) address.province,
    ]);
    final fallbackAddressLine = [
      address.countryName,
      address.province,
      address.city,
      address.district,
      address.township,
      address.street,
      address.streetNumber,
    ].map(_nonEmpty).nonNulls.toSet().join(', ');
    return AddressDetails(
      id: id,
      addressLine: _nonEmpty(address.addressLine) ?? _nonEmpty(fallbackAddressLine),
      countryCode: _nonEmpty(address.countryCode)?.toUpperCase() ?? _nonEmpty(previousAddress?.countryCode),
      countryName: _nonEmpty(address.countryName) ?? _nonEmpty(previousAddress?.countryName),
      adminArea: adminArea,
      locality: locality,
    );
  }

  AddressDetails _fromPlatformAddress(Address address) {
    var locality = address.locality ?? address.subLocality ?? address.featureName;
    if (locality == null || _invalidLocalityPattern.hasMatch(locality) || {address.subThoroughfare, address.countryName}.contains(locality)) {
      locality = address.subAdminArea;
    }
    return AddressDetails(
      id: id,
      addressLine: _nonEmpty(address.addressLine),
      countryCode: _nonEmpty(address.countryCode)?.toUpperCase(),
      countryName: _nonEmpty(address.countryName),
      adminArea: _nonEmpty(address.adminArea),
      locality: _nonEmpty(locality),
    );
  }

  Future<bool> _cacheAddress(
    AddressDetails address, {
    required LatLng requestLocation,
    required int requestAddressRevision,
  }) {
    // AMap can return a complete formatted address without an ISO country
    // code. It is still useful and safe to cache for display, even though it
    // cannot participate in country-code based filters.
    if (!address.isValid && _nonEmpty(address.addressLine) == null) return SynchronousFuture(false);
    if (!_isAddressRequestCurrent(requestLocation, requestAddressRevision)) return SynchronousFuture(false);

    final result = Completer<bool>();
    final previousWrite = _pendingAddressCacheWrites[this] ?? SynchronousFuture(null);
    late final Future<void> currentWrite;
    currentWrite = previousWrite
        .then((_) async {
          if (!_isAddressRequestCurrent(requestLocation, requestAddressRevision)) {
            result.complete(false);
            return;
          }

          try {
            await localMediaDb.updateAddress(id, address);
            if (!_isAddressRequestCurrent(requestLocation, requestAddressRevision)) {
              // The GPS changed while SQLite was writing. Restore the address that
              // belongs to the current entry before allowing a newer cache write
              // to run, so an old result cannot reappear after an app restart.
              await localMediaDb.updateAddress(id, addressDetails);
              result.complete(false);
              return;
            }

            // Publish the in-memory value only after the durable write succeeds.
            // This makes every later lookup a pure cache hit while still allowing
            // a future lookup to retry if SQLite persistence failed.
            addressDetails = address;
            result.complete(true);
          } catch (error, stack) {
            debugPrint('$runtimeType failed to cache address for entry=$this coordinates=$latLng error=$error\n$stack');
            result.complete(false);
          }
        })
        .whenComplete(() {
          if (identical(_pendingAddressCacheWrites[this], currentWrite)) {
            _pendingAddressCacheWrites.remove(this);
          }
          if (!result.isCompleted) result.complete(false);
        });
    _pendingAddressCacheWrites[this] = currentWrite;
    return result.future;
  }

  String? get _shortAddressOrNull => _nonEmpty(shortAddress);

  bool _isAddressRequestCurrent(LatLng requestLocation, int requestAddressRevision) {
    return addressRevision == requestAddressRevision && _sameCoordinates(latLng, requestLocation);
  }
}

class _PendingAddressLineRequest {
  final LatLng location;
  final int addressRevision;
  final bool usePhotonFallback;
  final Future<String?> future;

  const new({
    required this.location,
    required this.addressRevision,
    required this.usePhotonFallback,
    required this.future,
  });
}

String? _nonEmpty(String? value) {
  final normalized = value?.trim();
  return normalized == null || normalized.isEmpty ? null : normalized;
}

String? _firstNonEmpty(Iterable<String?> values) {
  for (final value in values) {
    final normalized = _nonEmpty(value);
    if (normalized != null) return normalized;
  }
  return null;
}

bool _sameCoordinates(LatLng? a, LatLng? b) {
  return a?.latitude == b?.latitude && a?.longitude == b?.longitude;
}
