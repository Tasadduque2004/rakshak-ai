import 'dart:convert';
import 'package:battery_plus/battery_plus.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import 'backup_service.dart';

class NearbyPlace {
  final String name;
  final String type;
  final double lat;
  final double lng;
  final double distanceKm;
  final String phone;

  NearbyPlace({
    required this.name,
    required this.type,
    required this.lat,
    required this.lng,
    required this.distanceKm,
    required this.phone,
  });
}

class EmergencyService {
  static Future<Position?> getCurrentLocation() async {
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) return null;

    LocationPermission perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied) return null;
    }
    if (perm == LocationPermission.deniedForever) return null;

    return Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
    );
  }

  static Future<int> getBatteryLevel() async {
    try {
      return await Battery().batteryLevel;
    } catch (_) {
      return 100;
    }
  }

  static Future<void> callNumber(String number) async {
    final uri = Uri(scheme: 'tel', path: number);
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  static Future<void> openMaps(double lat, double lng, {String label = 'Emergency'}) async {
    final uri = Uri.parse('https://www.google.com/maps/search/?api=1&query=$lat,$lng');
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  static Future<String> triggerSos({
    required String triggerType,
    String emergencyCallNumber = '108',
  }) async {
    final pos = await getCurrentLocation();
    final battery = await getBatteryLevel();
    final lat = pos?.latitude ?? 28.6139;
    final lng = pos?.longitude ?? 77.2090;

    String sessionId = 'offline';
    try {
      sessionId = await BackupService.createLiveSosSession(
        lat: lat,
        lng: lng,
        battery: battery,
        triggerType: triggerType,
      );
    } catch (_) {}

    final profile = await BackupService.loadProfile();
    final contacts = List<String>.from(profile['contacts'] ?? []);
    final trackerUrl = 'https://tasadduque2004.github.io/rakshak-ai/?sos=$sessionId';
    final mapUrl = 'https://maps.google.com/?q=$lat,$lng';

    final msg = Uri.encodeComponent(
      'EMERGENCY SOS! (${profile['name']})\n'
      'Blood Group: ${profile['bloodGroup']}\n'
      'Medical: ${profile['medicalNotes']}\n'
      'Battery: $battery%\n'
      'Location: $mapUrl\n'
      'Live Tracker: $trackerUrl',
    );

    if (contacts.isNotEmpty) {
      final cleanNum = contacts.first.replaceAll(RegExp(r'[^0-9+]'), '');
      final waUri = Uri.parse('https://wa.me/$cleanNum?text=$msg');
      if (await canLaunchUrl(waUri)) {
        await launchUrl(waUri, mode: LaunchMode.externalApplication);
      } else {
        await launchUrl(Uri.parse('sms:$cleanNum?body=$msg'));
      }
    }

    await callNumber(emergencyCallNumber);
    return sessionId;
  }

  static Future<List<NearbyPlace>> fetchNearby(double lat, double lng, String amenity) async {
    final query = '[out:json][timeout:12];(node["amenity"="$amenity"](around:8000,$lat,$lng);way["amenity"="$amenity"](around:8000,$lat,$lng););out center 12;';
    final res = await http
        .post(
          Uri.parse('https://overpass-api.de/api/interpreter'),
          body: {'data': query},
        )
        .timeout(const Duration(seconds: 14));

    if (res.statusCode != 200) return [];
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    final elements = (data['elements'] as List?) ?? [];

    final List<NearbyPlace> list = [];
    for (final el in elements) {
      final tags = (el['tags'] as Map?) ?? {};
      final elLat = (el['lat'] ?? el['center']?['lat'])?.toDouble();
      final elLng = (el['lon'] ?? el['center']?['lon'])?.toDouble();
      if (elLat == null || elLng == null) continue;

      final distMeters = Geolocator.distanceBetween(lat, lng, elLat, elLng);
      list.add(NearbyPlace(
        name: (tags['name'] ?? (amenity == 'police' ? 'Police Station / Chowki' : 'Hospital / Clinic')).toString(),
        type: amenity,
        lat: elLat,
        lng: elLng,
        distanceKm: distMeters / 1000.0,
        phone: (tags['phone'] ?? tags['contact:phone'] ?? '').toString(),
      ));
    }

    list.sort((a, b) => a.distanceKm.compareTo(b.distanceKm));
    return list;
  }
}

