import '../../state/app_state.dart';
import 'sky.dart';

/// O céu de agora, no lugar da corrida mais recente com GPS.
({SkyInfo sky, double lat, double lon}) skyNow(AppState app, DateTime now) {
  var lat = SkyInfo.defaultLat, lon = SkyInfo.defaultLon;
  for (final a in app.activities) {
    final first = a.preview.split(';').first.split(',');
    if (first.length != 2) continue;
    final la = double.tryParse(first[0]), lo = double.tryParse(first[1]);
    if (la != null && lo != null) {
      lat = la;
      lon = lo;
      break;
    }
  }
  return (sky: SkyInfo.at(now, lat: lat, lon: lon).withWeather(app.weather), lat: lat, lon: lon);
}
