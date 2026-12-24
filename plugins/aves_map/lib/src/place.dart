import 'package:aves_map/src/coordinate.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';

@immutable
class MapAddress extends Equatable {
  final String? addressLine;
  final String? countryCode;
  final String? countryName;
  final String? province;
  final String? city;
  final String? district;
  final String? township;
  final String? street;
  final String? streetNumber;

  const new({
    this.addressLine,
    this.countryCode,
    this.countryName,
    this.province,
    this.city,
    this.district,
    this.township,
    this.street,
    this.streetNumber,
  });

  @override
  List<Object?> get props => [
    addressLine,
    countryCode,
    countryName,
    province,
    city,
    district,
    township,
    street,
    streetNumber,
  ];
}

@immutable
class PlaceResult extends Equatable {
  final String id;
  final String name;
  final String address;
  final Wgs84Coordinate coordinate;
  final String? province;
  final String? city;
  final String? district;

  const new({
    required this.id,
    required this.name,
    required this.address,
    required this.coordinate,
    this.province,
    this.city,
    this.district,
  });

  @override
  List<Object?> get props => [id, name, address, coordinate, province, city, district];
}
