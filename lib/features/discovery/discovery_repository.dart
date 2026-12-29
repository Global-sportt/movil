import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:geocoding/geocoding.dart' as geo;

import '../../core/api.dart';
import '../auth/session_view_model.dart';

typedef Area = ({String city, double? latitude, double? longitude});
typedef City = ({String name, String department});

String normalizeCity(String value) {
  final lower = value.toLowerCase();
  const from = 'áéíóúü';
  const to = 'aeiouu';
  return lower.replaceAllMapped(
    RegExp('[áéíóúü]'),
    (m) => to[from.indexOf(m[0]!)],
  );
}

typedef Venue = ({
  String? slug,
  String name,
  String? address,
  String? photo,
  double? distance,
});

class DiscoveryRepository {
  DiscoveryRepository(this._api);
  final Api _api;

  Future<List<City>> cities() async {
    final list = await _api.get<List<dynamic>>('auth/residence-cities');
    return list.whereType<Json>().map((item) {
      final name = item['name'];
      final dept = item['department'];
      if (name is! String || dept is! String) {
        throw const Failure(Problem.invalidData);
      }
      return (name: name, department: dept);
    }).toList();
  }

  Future<Area?> locate() async {
    if (!await Geolocator.isLocationServiceEnabled()) return null;
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission != LocationPermission.always &&
        permission != LocationPermission.whileInUse) {
      return null;
    }
    final pos = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.medium,
        timeLimit: Duration(seconds: 12),
      ),
    );
    final addresses = await geo.Geocoding()
        .placemarkFromCoordinates(pos.latitude, pos.longitude)
        .timeout(const Duration(seconds: 10));
    final city = addresses.firstOrNull?.locality;
    if (city == null || city.trim().isEmpty) return null;
    return (city: city, latitude: pos.latitude, longitude: pos.longitude);
  }

  Future<Json> byCity(String city) =>
      _api.get<Json>('public/establishments', params: {'city': city});
}

List<Venue> parseVenues(Json result, {required bool nearby}) {
  final items = result['items'];
  if (items is! List<dynamic>) throw const Failure(Problem.invalidData);
  return items.whereType<Json>().where((v) => v['name'] is String).map((v) {
    final distance = v['distanceKm'];
    final photo = v['photoUrl'];
    return (
      slug: v['slug'] is String ? v['slug'] as String : null,
      name: v['name'] as String,
      address: v['address']?.toString(),
      photo: photo is String && Uri.tryParse(photo)?.scheme == 'https'
          ? photo
          : null,
      distance: nearby && distance is num ? distance.toDouble() : null,
    );
  }).toList();
}

final discoveryProvider = Provider(
  (ref) => DiscoveryRepository(ref.watch(apiProvider)),
);
final citiesProvider = FutureProvider.autoDispose(
  (ref) => ref.watch(discoveryProvider).cities(),
  retry: (_, _) => null,
);

class AreaViewModel extends Notifier<Area?> {
  @override
  Area? build() {
    final session = ref.read(sessionProvider).value;
    var account = session?.id;
    ref.listen(sessionProvider, (_, next) {
      if (next.isLoading || next.hasError) return;
      final id = next.value?.id;
      if (id == null || id != account) state = null;
      account = id;
    });
    return null;
  }

  void select(Area area) => state = area;
  void reset() => state = null;
}

final areaProvider = NotifierProvider<AreaViewModel, Area?>(AreaViewModel.new);

final venuesProvider = FutureProvider.autoDispose<List<Venue>>((ref) async {
  final area = ref.watch(areaProvider);
  if (area == null) return [];
  final nearby = area.latitude != null && area.longitude != null;
  final result = nearby
      ? await ref.read(sessionProvider.notifier).nearby({
          'latitude': area.latitude,
          'longitude': area.longitude,
        })
      : await ref.watch(discoveryProvider).byCity(area.city);
  return parseVenues(result, nearby: nearby);
}, retry: (_, _) => null);
