import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

bool _zonesReady = false;

/// Instante en la zona horaria del establecimiento; si la zona no existe o no
/// viene informada, conserva la hora del móvil.
DateTime inVenueZone(DateTime instant, String? timezone) {
  final zone = timezone?.trim();
  if (zone == null || zone.isEmpty) return instant.toLocal();
  if (!_zonesReady) {
    tzdata.initializeTimeZones();
    _zonesReady = true;
  }
  try {
    return tz.TZDateTime.from(instant, tz.getLocation(zone));
  } on tz.LocationNotFoundException {
    return instant.toLocal();
  }
}
