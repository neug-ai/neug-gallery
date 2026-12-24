import 'package:aves/model/metadata/address.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const address = AddressDetails(
    id: 42,
    addressLine: '浙江省杭州市西湖区',
    countryCode: 'CN',
    countryName: '中国',
    adminArea: '杭州市',
    locality: '西湖区',
  );

  test('address line survives database serialization', () {
    expect(AddressDetails.fromMap(address.toDbMap()), address);
  });

  test('address line survives entry id replacement', () {
    expect(
      address.copyWith(id: 84),
      const AddressDetails(
        id: 84,
        addressLine: '浙江省杭州市西湖区',
        countryCode: 'CN',
        countryName: '中国',
        adminArea: '杭州市',
        locality: '西湖区',
      ),
    );
  });
}
