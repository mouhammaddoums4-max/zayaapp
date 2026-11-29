import 'dart:math' as math;

/// Repères approximatifs au centre des principales villes et communes guinéennes utilisées par ZAYA.
/// Les distances sont à vol d'oiseau entre centres urbains, arrondies à 5 km ; elles ne suivent pas les routes.
/// Références des villes principales : Kuma Science, liste des 34 localités de Guinée (CC BY 4.0) et GeoNames.
const _guineaCityCenters = <String, (double, double)>{
  'kaloum': (9.5092, -13.7122),
  'dixinn': (9.5511, -13.6731),
  'matam': (9.5350, -13.6800),
  'ratoma': (9.5833, -13.6500),
  'matoto': (9.5765, -13.6120),
  'gbessia': (9.5780, -13.6200),
  'kagbelen': (9.6820, -13.3980),
  'lambanyi': (9.6120, -13.6360),
  'maneah': (9.7300, -13.4200),
  'sanoyah': (9.6300, -13.6200),
  'sonfonia': (9.6560, -13.6120),
  'tombolia': (9.5980, -13.5980),
  'kassa': (9.4900, -13.8200),
  'conakry': (9.5370, -13.6780),
  'coyah': (9.7000, -13.3833),
  'dubreka': (9.7897, -13.4989),
  'kindia': (10.0497, -12.8542),
  'boke': (10.9314, -14.2892),
  'kamsar': (10.6500, -14.6200),
  'labe': (11.3167, -12.2833),
  'mamou': (10.3833, -12.0833),
  'kankan': (10.3833, -9.3000),
  'siguiri': (11.4189, -9.1644),
  'faranah': (10.0333, -10.7333),
  'nzerekore': (7.7522, -8.8217),
  'kissidougou': (9.1833, -10.1000),
  'gueckedou': (8.5667, -10.1333),
};

String normalizeCityName(String city) {
  var value = city.toLowerCase().trim().replaceAll('’', "'");
  const replacements = <String, String>{
    'é': 'e',
    'è': 'e',
    'ê': 'e',
    'ë': 'e',
    'à': 'a',
    'â': 'a',
    'î': 'i',
    'ï': 'i',
    'ô': 'o',
    'ö': 'o',
    'ù': 'u',
    'û': 'u',
    'ü': 'u',
    'ç': 'c',
  };
  for (final entry in replacements.entries) {
    value = value.replaceAll(entry.key, entry.value);
  }
  if (value.startsWith('conakry')) {
    final separator = value.indexOf('—');
    if (separator >= 0) value = value.substring(separator + 1).trim();
    final hyphen = value.indexOf('-');
    if (separator < 0 && hyphen >= 0) value = value.substring(hyphen + 1).trim();
  }
  return value.replaceAll("'", '').replaceAll(' ', '');
}

/// Distance indicative entre les centres des villes de profil, sans lire la position GPS du membre.
int? approximateCityDistanceKm(String? origin, String? destination) {
  if (origin == null || destination == null) return null;
  final a = _guineaCityCenters[normalizeCityName(origin)];
  final b = _guineaCityCenters[normalizeCityName(destination)];
  if (a == null || b == null) return null;
  const earthRadiusKm = 6371.0;
  final lat1 = a.$1 * math.pi / 180;
  final lat2 = b.$1 * math.pi / 180;
  final deltaLat = (b.$1 - a.$1) * math.pi / 180;
  final deltaLon = (b.$2 - a.$2) * math.pi / 180;
  final h = math.pow(math.sin(deltaLat / 2), 2) + math.cos(lat1) * math.cos(lat2) * math.pow(math.sin(deltaLon / 2), 2);
  final km = 2 * earthRadiusKm * math.asin(math.sqrt(h.clamp(0, 1)));
  return (km / 5).round() * 5;
}

String countryFlag(String? countryCode) {
  final code = countryCode?.toUpperCase();
  if (code == null || code.length != 2 || !RegExp(r'^[A-Z]{2}$').hasMatch(code)) return '';
  return String.fromCharCodes(code.codeUnits.map((unit) => 0x1F1E6 + unit - 65));
}
