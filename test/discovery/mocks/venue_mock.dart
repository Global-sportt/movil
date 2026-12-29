import 'package:movil/features/discovery/discovery_repository.dart';
import 'package:movil/core/api.dart';

const slug = 'cancha-central';
const name = 'Sede de prueba';
const address = 'Dirección de prueba';
const description = 'Información de la sede';
const distance = 2.5;
const Venue banner = (
  slug: slug,
  name: name,
  address: address,
  photo: null,
  distance: distance,
);
const Venue unavailableBanner = (
  slug: null,
  name: name,
  address: null,
  photo: null,
  distance: null,
);
const Json detail = {
  'name': name,
  'city': 'Cali',
  'address': address,
  'description': description,
};
const Json invalidDetail = {'city': 'Cali'};
