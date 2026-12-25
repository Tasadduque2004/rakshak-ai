import 'dart:async';
import 'dart:math';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:sensors_plus/sensors_plus.dart';
import '../services/backup_service.dart';
import '../services/emergency_service.dart';
import '../services/update_service.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tab = 0;
  bool _crashSensor = true;
  bool _countdownOpen = false;
  StreamSubscription<UserAccelerometerEvent>? _accelSub;
  String? _lastSosId;

  // Profile & Backup
  final _nameCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  final _contactCtrl = TextEditingController();
  String _bloodGroup = 'O+';
  List<String> _contacts = [];
  String _backupStatus = 'Checking cloud...';

  // Nearby Police & Hospitals
  bool _loadingNearby = false;
  List<NearbyPlace> _policeList = [];
  List<NearbyPlace> _hospitalList = [];

  // AI First-Aid & Legal Chat
  final _aiInputCtrl = TextEditingController();
  final List<Map<String, String>> _aiMessages = [
    {
      'sender': 'ai',
      'text': 'Namaste! Main Rakshak AI hoon. Emergency First-Aid (accident, bleeding, heart attack) ya Police/Crime Branch/Cyber Fraud FIR ke baare mein kuch bhi puchein.',
    }
  ];

  @override
  void initState() {
    super.initState();
    _loadProfile();
    _startCrashSensor();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      UpdateService.checkForUpdate(context);
    });
  }

  @override
  void dispose() {
    _accelSub?.cancel();
    _nameCtrl.dispose();
    _notesCtrl.dispose();
    _contactCtrl.dispose();
    _aiInputCtrl.dispose();
    super.dispose();
  }

  void _startCrashSensor() {
    _accelSub?.cancel();
    _accelSub = userAccelerometerEventStream().listen((e) {
      if (!_crashSensor || _countdownOpen) return;
      final gForce = sqrt(e.x * e.x + e.y * e.y + e.z * e.z);
      if (gForce > 32.0) {
        _openSosCountdown('AI Crash/Impact Sensor');
      }
    });
  }

  Future<void> _loadProfile() async {
    final p = await BackupService.loadProfile();
    if (!mounted) return;
    setState(() {
      _nameCtrl.text = (p['name'] ?? '').toString();
      _bloodGroup = (p['bloodGroup'] ?? 'O+').toString();
      _notesCtrl.text = (p['medicalNotes'] ?? '').toString();
      _contacts = List<String>.from(p['contacts'] ?? []);
      _backupStatus = FirebaseAuth.instance.currentUser != null
          ? 'Cloud Auto-Backup Active (${FirebaseAuth.instance.currentUser?.email})'
          : 'Local Mode (Login for Cloud Backup)';
    });
  }

  Future<void> _saveProfile() async {
    await BackupService.saveProfile(
      name: _nameCtrl.text.trim(),
      bloodGroup: _bloodGroup,
      medicalNotes: _notesCtrl.text.trim(),
      contacts: _contacts,
    );
    if (!mounted) return;
    setState(() => _backupStatus = 'Synced to Firebase Cloud just now!');
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Profile & Contacts Cloud par backup ho gaye!')),
    );
  }

  void _openSosCountdown(String triggerType, {String callNumber = '108'}) {
    if (_countdownOpen) return;
    _countdownOpen = true;
    int sec = 10;
    Timer? timer;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          timer ??= Timer.periodic(const Duration(seconds: 1), (t) async {
            if (sec <= 1) {
              t.cancel();
              if (ctx.mounted) Navigator.pop(ctx);
              _countdownOpen = false;
              final sid = await EmergencyService.triggerSos(
                triggerType: triggerType,
                emergencyCallNumber: callNumber,
              );
              if (mounted) {
                setState(() => _lastSosId = sid);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('SOS Activated! Live ID: $sid')),
                );
              }
            } else {
              setDlgState(() => sec--);
            }
          });

          return AlertDialog(
            backgroundColor: const Color(0xFF2B0909),
            title: const Text('EMERGENCY SOS', style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Trigger: $triggerType', style: const TextStyle(color: Colors.white70)),
                const SizedBox(height: 16),
                Text('$sec', style: const TextStyle(fontSize: 54, fontWeight: FontWeight.bold, color: Colors.redAccent)),
                const SizedBox(height: 8),
                Text('Seconds mein $callNumber call + Family Alert + Live GPS bhej diya jayega.', textAlign: TextAlign.center),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () {
                  timer?.cancel();
                  _countdownOpen = false;
                  Navigator.pop(ctx);
                },
                child: const Text('CANCEL (Safe Hoon)', style: TextStyle(color: Colors.greenAccent)),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
                onPressed: () async {
                  timer?.cancel();
                  _countdownOpen = false;
                  Navigator.pop(ctx);
                  final sid = await EmergencyService.triggerSos(
                    triggerType: triggerType,
                    emergencyCallNumber: callNumber,
                  );
                  if (mounted) setState(() => _lastSosId = sid);
                },
                child: const Text('SEND NOW'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _loadNearby() async {
    setState(() => _loadingNearby = true);
    try {
      final pos = await EmergencyService.getCurrentLocation();
      if (pos == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('GPS location on karein aur permission dein.')),
          );
        }
        return;
      }
      final results = await Future.wait([
        EmergencyService.fetchNearby(pos.latitude, pos.longitude, 'police'),
        EmergencyService.fetchNearby(pos.latitude, pos.longitude, 'hospital'),
      ]);
      if (mounted) {
        setState(() {
          _policeList = results[0];
          _hospitalList = results[1];
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error: $e')));
      }
    } finally {
      if (mounted) setState(() => _loadingNearby = false);
    }
  }

  void _openFakeCall() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          backgroundColor: const Color(0xFF0E141B),
          body: SafeArea(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 64),
                  child: Column(
                    children: [
                      CircleAvatar(radius: 44, backgroundColor: Colors.blueGrey, child: Icon(Icons.person, size: 48)),
                      SizedBox(height: 16),
                      Text('Papa (Control Room)', style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold)),
                      SizedBox(height: 6),
                      Text('Incoming Call...', style: TextStyle(color: Colors.greenAccent, fontSize: 16)),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 56),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      FloatingActionButton.large(
                        heroTag: 'decline',
                        backgroundColor: Colors.red,
                        onPressed: () => Navigator.pop(context),
                        child: const Icon(Icons.call_end),
                      ),
                      FloatingActionButton.large(
                        heroTag: 'accept',
                        backgroundColor: Colors.green,
                        onPressed: () {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Fake Call Connected — Bolne ki acting karein aur safe jagah jayein!')),
                          );
                          Navigator.pop(context);
                        },
                        child: const Icon(Icons.call),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _askAi(String query) {
    if (query.trim().isEmpty) return;
    final q = query.toLowerCase();
    String reply;
    if (q.contains('bleed') || q.contains('khoon') || q.contains('cut')) {
      reply = '1. Saaf kapde ya gauze se zakhm par seedha aur mazboot dabav (direct pressure) rakhein.\n2. Haddi tooti na ho toh chot wale hisse ko dil se upar rakhein.\n3. Kapda khoon se bheeg jaye toh purana mat hatayein, upar naya kapda rakhein.\n4. Turant 108 call karein.';
    } else if (q.contains('heart') || q.contains('chest') || q.contains('cpr') || q.contains('dil')) {
      reply = '1. Patient ko aaram se bithayein/litayein aur tight kapde dheele karein.\n2. Agar behosh hai aur saans nahi chal rahi toh CPR shuru karein: Chhaati ke beechon-beech 100-120/min ki speed se zor se press karein.\n3. Turant 108 Ambulance bulayein.';
    } else if (q.contains('accident') || q.contains('bike') || q.contains('crash')) {
      reply = '1. Agar neck ya peeth mein chot ka shaq ho toh patient ko mat hilayein aur HELMET mat utarein jab tak ambulance na aaye.\n2. Road se traffic side karein aur 108 / 112 call karein.\n3. Bleeding rokne ke liye saaf kapde se dabav dein.';
    } else if (q.contains('cyber') || q.contains('fraud') || q.contains('scam') || q.contains('upi')) {
      reply = '1. Turant National Cyber Crime Helpline 1930 par call karein (Golden Hour ke andar paise freeze ho sakte hain).\n2. cybercrime.gov.in par complaint darj karein.\n3. Transaction ID, screenshot, aur fraud number save rakhein aur nearest Cyber Cell / Thana jayein.';
    } else if (q.contains('police') || q.contains('fir') || q.contains('crime') || q.contains('chori')) {
      reply = '1. Kisi bhi area ke Thana mein aap "Zero FIR" darj karwa sakte hain (police mana nahi kar sakti).\n2. Serious crime ya organized scam ke liye District Crime Branch / SP office mein written complaint aur evidence (call recording, CCTV, location) jama karein.\n3. Emergency ke liye 112 aur Women Help ke liye 1091/181 dial karein.';
    } else if (q.contains('snake') || q.contains('saamp')) {
      reply = '1. Patient ko bilkul shaant rakhein — chalne/daudne na dein.\n2. Zakhm ko kaatein ya chusein nahi aur tight patti (tourniquet) mat bandhein.\n3. Turant anti-venom wale nearest Govt Hospital lekar jayein (108 call karein).';
    } else {
      reply = 'Emergency Protocol:\n• Medical/Ambulance: 108\n• All-in-One Police/Fire/Medical: 112\n• Cyber Fraud: 1930\n• Women Helpline: 1091\n\nSpecific madad ke liye likhein: "bleeding", "accident", "heart attack", "cyber fraud", "FIR", ya "snake bite".';
    }

    setState(() {
      _aiMessages.add({'sender': 'user', 'text': query});
      _aiMessages.add({'sender': 'ai', 'text': reply});
      _aiInputCtrl.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      _buildSosTab(),
      _buildNearbyPoliceTab(),
      _buildAiTab(),
      _buildProfileTab(),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Rakshak AI', style: TextStyle(fontWeight: FontWeight.bold)),
        actions: [
          IconButton(
            tooltip: 'Check App Update',
            icon: const Icon(Icons.system_update_alt),
            onPressed: () => UpdateService.checkForUpdate(context, manual: true),
          ),
        ],
      ),
      body: pages[_tab],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) {
          setState(() => _tab = i);
          if (i == 1 && _policeList.isEmpty && _hospitalList.isEmpty) {
            _loadNearby();
          }
        },
        destinations: const [
          NavigationDestination(icon: Icon(Icons.sos), label: 'SOS'),
          NavigationDestination(icon: Icon(Icons.local_police), label: 'Police & Map'),
          NavigationDestination(icon: Icon(Icons.psychology), label: 'AI Guide'),
          NavigationDestination(icon: Icon(Icons.cloud_done), label: 'Backup'),
        ],
      ),
    );
  }

  Widget _buildSosTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Center(
          child: GestureDetector(
            onTap: () => _openSosCountdown('Manual SOS Button', callNumber: '108'),
            child: Container(
              width: 190,
              height: 190,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.redAccent,
                boxShadow: [BoxShadow(color: Colors.redAccent.withValues(alpha: 0.45), blurRadius: 30, spreadRadius: 6)],
              ),
              child: const Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.emergency_share, size: 54, color: Colors.white),
                  SizedBox(height: 6),
                  Text('SOS HELP', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.white)),
                  Text('Tap for Ambulance & Alert', style: TextStyle(fontSize: 11, color: Colors.white70)),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 20),
        if (_lastSosId != null)
          Card(
            color: Colors.green.shade900,
            child: ListTile(
              leading: const Icon(Icons.share_location),
              title: const Text('Live SOS Tracker Active'),
              subtitle: Text('https://tasadduque2004.github.io/rakshak-ai/?sos=$_lastSosId'),
            ),
          ),
        SwitchListTile(
          title: const Text('AI Accident / Crash Sensor'),
          subtitle: const Text('Jhatka/Crash detect hone par 10-sec countdown chalu hoga'),
          value: _crashSensor,
          onChanged: (v) => setState(() => _crashSensor = v),
        ),
        const SizedBox(height: 8),
        const Text('One-Tap Emergency Helplines (India)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            _quickBtn('108 Ambulance', Icons.local_hospital, Colors.green, () => EmergencyService.callNumber('108')),
            _quickBtn('112 Police/All', Icons.shield, Colors.blue, () => EmergencyService.callNumber('112')),
            _quickBtn('1091 Women', Icons.woman, Colors.purple, () => EmergencyService.callNumber('1091')),
            _quickBtn('1930 Cyber Fraud', Icons.security, Colors.orange, () => EmergencyService.callNumber('1930')),
            _quickBtn('Fake Call Escape', Icons.ring_volume, Colors.teal, _openFakeCall),
          ],
        ),
      ],
    );
  }

  Widget _quickBtn(String title, IconData icon, Color color, VoidCallback onTap) {
    return ElevatedButton.icon(
      style: ElevatedButton.styleFrom(backgroundColor: color, foregroundColor: Colors.white),
      onPressed: onTap,
      icon: Icon(icon, size: 18),
      label: Text(title),
    );
  }

  Widget _buildNearbyPoliceTab() {
    return RefreshIndicator(
      onRefresh: _loadNearby,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ElevatedButton.icon(
            onPressed: _loadingNearby ? null : _loadNearby,
            icon: const Icon(Icons.my_location),
            label: Text(_loadingNearby ? 'Area Scan Ho Raha Hai...' : 'Nearest Police & Hospitals Scan Karein'),
          ),
          const SizedBox(height: 14),
          const Text('Nearest Police Stations / Crime Branch Area', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          if (_policeList.isEmpty && !_loadingNearby)
            const Padding(padding: EdgeInsets.all(8), child: Text('Scan button dabayein ya GPS on karein.')),
          ..._policeList.take(5).map((p) => _placeCard(p, Icons.local_police, Colors.blueAccent)),
          const SizedBox(height: 16),
          const Text('Nearest Hospitals & Trauma Centers', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          ..._hospitalList.take(5).map((p) => _placeCard(p, Icons.local_hospital, Colors.greenAccent)),
          const SizedBox(height: 16),
          const Card(
            child: Padding(
              padding: EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Police & Crime Branch Quick Info', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                  SizedBox(height: 6),
                  Text('• Zero FIR: Kisi bhi police station mein FIR likhwa sakte hain chahe crime kisi aur area mein hua ho.'),
                  Text('• Cyber Crime Branch: Online fraud hone par turant 1930 dial karein.'),
                  Text('• Women / Child Safety: 1091 / 181 / 1098 (24x7 toll-free).'),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _placeCard(NearbyPlace p, IconData icon, Color color) {
    return Card(
      child: ListTile(
        leading: Icon(icon, color: color),
        title: Text(p.name),
        subtitle: Text('${p.distanceKm.toStringAsFixed(2)} km door${p.phone.isNotEmpty ? ' • ${p.phone}' : ''}'),
        trailing: Wrap(
          spacing: 4,
          children: [
            if (p.phone.isNotEmpty)
              IconButton(
                icon: const Icon(Icons.call, color: Colors.greenAccent),
                onPressed: () => EmergencyService.callNumber(p.phone),
              ),
            IconButton(
              icon: const Icon(Icons.directions, color: Colors.lightBlueAccent),
              onPressed: () => EmergencyService.openMaps(p.lat, p.lng, label: p.name),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAiTab() {
    return Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.all(8),
          child: Row(
            children: ['Bleeding', 'Heart Attack / CPR', 'Road Accident', 'Cyber Fraud', 'Police Zero FIR', 'Snake Bite']
                .map((topic) => Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ActionChip(label: Text(topic), onPressed: () => _askAi(topic)),
                    ))
                .toList(),
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.all(12),
            itemCount: _aiMessages.length,
            itemBuilder: (_, i) {
              final m = _aiMessages[i];
              final isUser = m['sender'] == 'user';
              return Align(
                alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  padding: const EdgeInsets.all(12),
                  constraints: const BoxConstraints(maxWidth: 310),
                  decoration: BoxDecoration(
                    color: isUser ? Colors.redAccent : Colors.white10,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(m['text'] ?? ''),
                ),
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _aiInputCtrl,
                  decoration: const InputDecoration(
                    hintText: 'First-Aid ya Police/Crime sawal puchein...',
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: _askAi,
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                icon: const Icon(Icons.send),
                onPressed: () => _askAi(_aiInputCtrl.text),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildProfileTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          color: Colors.blueGrey.shade900,
          child: ListTile(
            leading: const Icon(Icons.cloud_sync, color: Colors.greenAccent),
            title: const Text('Firebase Auto-Backup Status'),
            subtitle: Text(_backupStatus),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _nameCtrl,
          decoration: const InputDecoration(labelText: 'Full Name', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            const Text('Blood Group: ', style: TextStyle(fontSize: 16)),
            const SizedBox(width: 12),
            DropdownButton<String>(
              value: ['A+', 'A-', 'B+', 'B-', 'O+', 'O-', 'AB+', 'AB-'].contains(_bloodGroup) ? _bloodGroup : 'O+',
              items: ['A+', 'A-', 'B+', 'B-', 'O+', 'O-', 'AB+', 'AB-']
                  .map((bg) => DropdownMenuItem(value: bg, child: Text(bg)))
                  .toList(),
              onChanged: (v) => setState(() => _bloodGroup = v ?? 'O+'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _notesCtrl,
          decoration: const InputDecoration(labelText: 'Medical Notes / Allergies / Sugar-BP', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _contactCtrl,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'Emergency Contact (+91...)',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 8),
            ElevatedButton(
              onPressed: () {
                final c = _contactCtrl.text.trim();
                if (c.isNotEmpty) {
                  setState(() {
                    _contacts.add(c);
                    _contactCtrl.clear();
                  });
                  _saveProfile();
                }
              },
              child: const Text('Add'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ..._contacts.map((c) => ListTile(
              leading: const Icon(Icons.contact_phone),
              title: Text(c),
              trailing: IconButton(
                icon: const Icon(Icons.delete, color: Colors.redAccent),
                onPressed: () {
                  setState(() => _contacts.remove(c));
                  _saveProfile();
                },
              ),
            )),
        const SizedBox(height: 14),
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent, foregroundColor: Colors.white),
          onPressed: _saveProfile,
          icon: const Icon(Icons.backup),
          label: const Text('Save & Sync Cloud Backup'),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: () => UpdateService.checkForUpdate(context, manual: true),
          icon: const Icon(Icons.system_update),
          label: const Text('Check GitHub App Update'),
        ),
        if (FirebaseAuth.instance.currentUser != null)
          TextButton.icon(
            onPressed: () => FirebaseAuth.instance.signOut(),
            icon: const Icon(Icons.logout, color: Colors.redAccent),
            label: const Text('Sign Out', style: TextStyle(color: Colors.redAccent)),
          ),
      ],
    );
  }
}

