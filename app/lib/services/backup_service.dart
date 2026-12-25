import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

class BackupService {
  static final _db = FirebaseFirestore.instance;
  static final _auth = FirebaseAuth.instance;

  static Future<void> saveProfile({
    required String name,
    required String bloodGroup,
    required String medicalNotes,
    required List<String> contacts,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final data = {
      'name': name,
      'bloodGroup': bloodGroup,
      'medicalNotes': medicalNotes,
      'contacts': contacts,
      'updatedAt': DateTime.now().toIso8601String(),
    };
    await prefs.setString('local_profile', jsonEncode(data));

    final user = _auth.currentUser;
    if (user != null) {
      await _db.collection('users').doc(user.uid).set({
        ...data,
        'email': user.email ?? '',
        'serverUpdatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    }
  }

  static Future<Map<String, dynamic>> loadProfile() async {
    final prefs = await SharedPreferences.getInstance();
    final user = _auth.currentUser;

    if (user != null) {
      try {
        final doc = await _db.collection('users').doc(user.uid).get();
        if (doc.exists && doc.data() != null) {
          final d = doc.data()!;
          final clean = {
            'name': d['name'] ?? '',
            'bloodGroup': d['bloodGroup'] ?? 'O+',
            'medicalNotes': d['medicalNotes'] ?? '',
            'contacts': List<String>.from(d['contacts'] ?? []),
            'updatedAt': d['updatedAt'] ?? '',
          };
          await prefs.setString('local_profile', jsonEncode(clean));
          return clean;
        }
      } catch (_) {}
    }

    final raw = prefs.getString('local_profile');
    if (raw != null) {
      return Map<String, dynamic>.from(jsonDecode(raw));
    }
    return {
      'name': user?.displayName ?? 'Rakshak User',
      'bloodGroup': 'O+',
      'medicalNotes': 'No known allergies',
      'contacts': <String>[],
      'updatedAt': '',
    };
  }

  static Future<String> createLiveSosSession({
    required double lat,
    required double lng,
    required int battery,
    required String triggerType,
  }) async {
    final user = _auth.currentUser;
    final profile = await loadProfile();
    final docRef = _db.collection('sos_sessions').doc();
    await docRef.set({
      'uid': user?.uid ?? 'guest',
      'name': profile['name'],
      'bloodGroup': profile['bloodGroup'],
      'medicalNotes': profile['medicalNotes'],
      'lat': lat,
      'lng': lng,
      'battery': battery,
      'triggerType': triggerType,
      'active': true,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    return docRef.id;
  }

  static Future<void> updateLiveSosLocation(String sessionId, double lat, double lng, int battery) async {
    await _db.collection('sos_sessions').doc(sessionId).set({
      'lat': lat,
      'lng': lng,
      'battery': battery,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }
}
