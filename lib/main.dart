// lib/main.dart - app entry + home (create/join)
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'board.dart';
import 'core.dart';
import 'firebase_options.dart';
import 'room_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Screen pehle kholo — init fail/hang ho to white screen nahi, wajah dikhegi.
  runApp(const BaithakApp());
}

Future<String?> _initApp() async {
  try {
    await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform)
        .timeout(const Duration(seconds: 15));
  } catch (e) {
    // duplicate-app matlab native config se pehle hi init hai — app chal sakti hai.
    if (!'$e'.contains('duplicate-app')) return 'Firebase start nahi hua: $e';
  }
  try {
    if (FirebaseAuth.instance.currentUser == null) {
      await FirebaseAuth.instance.signInAnonymously().timeout(const Duration(seconds: 15));
    }
  } catch (e) {
    return 'Login nahi hua, internet check karke dobara try karo: $e';
  }
  try { await Sfx.init(); } catch (_) {}
  return null;
}

class BaithakApp extends StatelessWidget {
  const BaithakApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Baithak Ludo',
        debugShowCheckedModeBanner: false,
        theme: ThemeData.dark(useMaterial3: true).copyWith(colorScheme: ColorScheme.fromSeed(seedColor: kGold, brightness: Brightness.dark), scaffoldBackgroundColor: kBg1),
        home: const _Gate(),
      );
}

class _Gate extends StatefulWidget {
  const _Gate();
  @override
  State<_Gate> createState() => _GateState();
}

class _GateState extends State<_Gate> {
  late Future<String?> _f;
  @override
  void initState() { super.initState(); _f = _initApp(); }
  @override
  Widget build(BuildContext context) => FutureBuilder<String?>(
        future: _f,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Scaffold(body: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text('🎲 Baithak Ludo', style: TextStyle(fontSize: 32, fontWeight: FontWeight.bold, color: kGold)),
              SizedBox(height: 20),
              CircularProgressIndicator(),
            ])));
          }
          final err = snap.data;
          if (err != null) {
            return Scaffold(body: Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.error_outline, size: 48, color: Colors.redAccent),
              const SizedBox(height: 12),
              Text(err, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton(onPressed: () => setState(() => _f = _initApp()), child: const Text('Dobara try karo')),
            ]))));
          }
          return const Home();
        },
      );
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  final nameC = TextEditingController(), codeC = TextEditingController();
  int avatar = 0, played = 0, wins = 0;
  bool busy = false;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final sp = await SharedPreferences.getInstance();
    nameC.text = sp.getString('name') ?? '';
    avatar = sp.getInt('avatar') ?? 0;
    if (mounted) setState(() {});
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) return;
      final d = await FirebaseFirestore.instance.doc('users/$uid').get();
      played = (d.data()?['played'] as num?)?.toInt() ?? 0;
      wins = (d.data()?['wins'] as num?)?.toInt() ?? 0;
      if (mounted) setState(() {});
    } catch (_) {}
  }

  Future<void> _go(bool create) async {
    if (busy) return;
    final name = cleanName(nameC.text);
    if (!create && codeC.text.trim().length != 6) {
      toast(context, '6 harf ka code likho');
      return;
    }
    setState(() => busy = true);
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString('name', name);
      await sp.setInt('avatar', avatar);
      final r = await fns.httpsCallable(create ? 'createRoom' : 'joinRoom').call({'name': name, 'avatar': avatar, if (!create) 'roomId': codeC.text.trim().toUpperCase()});
      final rid = r.data['roomId'] as String;
      if (mounted) await Navigator.push(context, MaterialPageRoute(builder: (_) => RoomScreen(rid)));
    } catch (e) {
      if (mounted) toast(context, '$e'.replaceAll('Exception: ', ''));
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: gradientBg(
          child: SafeArea(
            child: ListView(padding: const EdgeInsets.all(22), children: [
              const SizedBox(height: 26),
              const Text('🎲 Baithak Ludo', textAlign: TextAlign.center, style: TextStyle(fontSize: 38, fontWeight: FontWeight.bold, color: kGold)),
              const Text('Doston ke saath Ludo + live voice baithak', textAlign: TextAlign.center, style: TextStyle(color: kMuted)),
              if (played > 0) Padding(padding: const EdgeInsets.only(top: 8), child: Text('🏆 $wins jeet / $played games', textAlign: TextAlign.center, style: const TextStyle(color: kMuted))),
              const SizedBox(height: 26),
              const Text('Avatar chuno'),
              const SizedBox(height: 8),
              Wrap(spacing: 10, runSpacing: 10, children: [
                for (var i = 0; i < kAvatars.length; i++) GestureDetector(onTap: () => setState(() => avatar = i), child: av(i, 52, ring: avatar == i ? kGold : null)),
              ]),
              const SizedBox(height: 18),
              TextField(controller: nameC, maxLength: 14, decoration: const InputDecoration(labelText: 'Tumhara naam', border: OutlineInputBorder())),
              FilledButton.icon(onPressed: busy ? null : () => _go(true), icon: const Icon(Icons.add_circle), label: const Text('Room banao')),
              const Padding(padding: EdgeInsets.symmetric(vertical: 14), child: Row(children: [Expanded(child: Divider()), Padding(padding: EdgeInsets.symmetric(horizontal: 10), child: Text('ya', style: TextStyle(color: kMuted))), Expanded(child: Divider())])),
              TextField(controller: codeC, maxLength: 6, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'Room code (6 harf)', border: OutlineInputBorder())),
              OutlinedButton.icon(onPressed: busy ? null : () => _go(false), icon: const Icon(Icons.login), label: const Text('Room join karo')),
              if (busy) const Padding(padding: EdgeInsets.only(top: 16), child: Center(child: CircularProgressIndicator())),
            ]),
          ),
        ),
      );
}
