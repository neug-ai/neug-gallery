import 'dart:math' as math;

import 'package:aves_map/aves_map.dart';
import 'package:aves_services_platform/aves_services_platform.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const transform = AmapCoordinateTransform();

  const chinaLocations = <String, Wgs84Coordinate>{
    '杭州西湖': Wgs84Coordinate(30.2431, 120.1509),
    '北京天安门': Wgs84Coordinate(39.9087, 116.3975),
    '上海外滩': Wgs84Coordinate(31.2400, 121.4904),
    '深圳市民中心': Wgs84Coordinate(22.5435, 114.0579),
    '广州塔': Wgs84Coordinate(23.1065, 113.3246),
    '成都天府广场': Wgs84Coordinate(30.6570, 104.0658),
    '西安钟楼': Wgs84Coordinate(34.2610, 108.9422),
    '南京玄武湖': Wgs84Coordinate(32.0734, 118.7977),
    '武汉黄鹤楼': Wgs84Coordinate(30.5443, 114.3046),
  };

  for (final entry in chinaLocations.entries) {
    test('${entry.key} WGS84 -> GCJ-02 -> WGS84 stays within 10 m', () {
      final gcj02 = transform.fromWgs84(entry.value);
      expect(gcj02.system, CoordinateSystem.gcj02);
      expect(_distanceMeters(entry.value, transform.toWgs84(gcj02)), lessThanOrEqualTo(10));
    });
  }

  const overseasLocations = <String, Wgs84Coordinate>{
    'Sydney Opera House': Wgs84Coordinate(-33.8568, 151.2153),
    'Tokyo Station': Wgs84Coordinate(35.6812, 139.7671),
    'Golden Gate Bridge': Wgs84Coordinate(37.8199, -122.4783),
  };

  for (final entry in overseasLocations.entries) {
    test('${entry.key} is not offset', () {
      final converted = transform.fromWgs84(entry.value);
      expect(converted.latitude, entry.value.latitude);
      expect(converted.longitude, entry.value.longitude);
      expect(transform.toWgs84(converted), entry.value);
    });
  }
}

double _distanceMeters(Wgs84Coordinate a, Wgs84Coordinate b) {
  const earthRadius = 6371000.0;
  final latitude1 = a.latitude * math.pi / 180;
  final latitude2 = b.latitude * math.pi / 180;
  final latitudeDelta = (b.latitude - a.latitude) * math.pi / 180;
  final longitudeDelta = (b.longitude - a.longitude) * math.pi / 180;
  final h = math.sin(latitudeDelta / 2) * math.sin(latitudeDelta / 2) + math.cos(latitude1) * math.cos(latitude2) * math.sin(longitudeDelta / 2) * math.sin(longitudeDelta / 2);
  return earthRadius * 2 * math.atan2(math.sqrt(h), math.sqrt(1 - h));
}
