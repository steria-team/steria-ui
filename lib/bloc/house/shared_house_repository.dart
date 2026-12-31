import 'dart:convert';

import 'package:steriaf/api/owner_http.dart' as http;
import 'package:steriaf/bloc/house/house_repository.dart';
import 'package:steriaf/bloc/map/city_features.dart';
import 'package:steriaf/data/featured_houses.dart';

import 'building_share_target.dart';
import 'house_data.dart';

class SharedHouseNotFound implements Exception {
  const SharedHouseNotFound();
}

/// Direct public deep-link read. Does not carry a session, send POSTs,
/// request automatic photo work, or use an address fallback.
class SharedHouseRepository {
  const SharedHouseRepository({this.get = http.get});

  final Future<http.Response> Function(Uri uri, {Map<String, String>? headers})
  get;

  Future<HouseData> load(BuildingShareTarget target, {bool openedFromShare = true}) async {
    final base = HouseRepository.baseUrl;
    final url = target.city == 'spb'
        ? Uri.parse('$base/v1/house/id/${target.id}')
        : Uri.parse('$base/v1/feature/${target.id}')
              .replace(queryParameters: {'city': target.city});
    final response = await get(url).timeout(const Duration(seconds: 15));
    if (response.statusCode == 404) throw const SharedHouseNotFound();
    if (response.statusCode != 200) throw StateError('card unavailable');
    final data =
        json.decode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    if (target.city == 'spb') {
      if (data['legacy_id'] != target.id ||
          (data['city_id'] != null && data['city_id'] != 'spb') ||
          data['feature_id'] != null)
        throw const SharedHouseNotFound();
      final house = HouseData.fromJson(data, openedFromShare: openedFromShare);
      if (!target.matches(house)) throw const SharedHouseNotFound();
      return withPhoto(house);
    }
    if (data['city'] != target.city || data['id'] != target.id) {
      throw const SharedHouseNotFound();
    }
    final raw = data['house'];
    if (raw != null &&
        (raw is! Map ||
            raw['city_id'] != target.city ||
            raw['feature_id'] != target.id))
      throw const SharedHouseNotFound();
    // A legitimate map contour without historical data still has a card.
    final house = FeatureDetail(data).displayHouse(
      HouseData(
        cityId: target.city,
        featureId: target.id,
        name: 'Здание',
        address: '',
        openedFromShare: openedFromShare,
      ),
    );
    if (!target.matches(house)) throw const SharedHouseNotFound();
    return house;
  }
}
