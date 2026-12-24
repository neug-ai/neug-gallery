import 'package:aves/geo/states.dart';
import 'package:aves_map/aves_map.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';

@immutable
class AddressDetails extends Equatable {
  final int id;
  final String? addressLine, countryCode, countryName, adminArea, locality;

  @override
  List<Object?> get props => [id, addressLine, countryCode, countryName, adminArea, locality];

  String? get place => locality != null && locality!.isNotEmpty ? locality : adminArea;

  String? get stateCode => GeoStates.stateCodeByName[stateName];

  String? get stateName => GeoStates.stateCountryCodes.contains(countryCode) ? adminArea : null;

  const new({
    required this.id,
    this.addressLine,
    this.countryCode,
    this.countryName,
    this.adminArea,
    this.locality,
  });

  AddressDetails copyWith({
    int? id,
  }) {
    return AddressDetails(
      id: id ?? this.id,
      addressLine: addressLine,
      countryCode: countryCode,
      countryName: countryName,
      adminArea: adminArea,
      locality: locality,
    );
  }

  // Keep the city in the field used by cityOf on both platforms.
  factory fromPhoton(int id, MapAddress place, {AddressDetails? previous}) {
    final country = place.countryCode?.toUpperCase() ?? previous?.countryCode;
    final cityInAdminArea = country == 'CN' || country == 'JP';
    return AddressDetails(
      id: id,
      countryCode: country,
      countryName: place.countryName ?? previous?.countryName,
      addressLine: place.addressLine,
      adminArea: cityInAdminArea ? place.city ?? place.province : place.province,
      locality: (cityInAdminArea ? null : place.city) ?? place.district ?? place.township,
    );
  }

  factory fromMap(Map map) {
    return AddressDetails(
      id: map['id'] as int,
      addressLine: map['addressLine'] as String?,
      countryCode: map['countryCode'] as String?,
      countryName: map['countryName'] as String?,
      adminArea: map['adminArea'] as String?,
      locality: map['locality'] as String?,
    );
  }

  Map<String, Object?> toMap() => {
    'id': id,
    'addressLine': addressLine,
    'countryCode': countryCode,
    'countryName': countryName,
    'adminArea': adminArea,
    'locality': locality,
  };

  Map<String, Object?> toDbMap() => toMap();

  bool get isValid {
    if (countryName?.isNotEmpty == true && countryCode == null) return false;
    return true;
  }
}
