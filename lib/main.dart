// lib/main.dart - app entry, Gmail login, home (create/join)
// v3.2: Gmail login + Google photo avatar. Cloud Functions hata diye —
// room create/join seedha Firestore transaction se hota hai, is liye
// [firebase_functions/not-found] error ab aa hi nahi sakta.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'board.dart';
import 'core.dart';
import 'firebase_options.dart';
import 'room_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const BaithakApp());
}

Future<String?> _initFirebase() async {
  try {
    await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform)
        .timeout(const Duration(seconds: 15));
  } catch (e) {
    if (!'$e'.contains('duplicate-app')) return 'Firebase start nahi hua: $e';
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
  void initState() { super.initState(); _f = _initFirebase(); }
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
              FilledButton(onPressed: () => setState(() => _f = _initFirebase()), child: const Text('Dobara try karo')),
            ]))));
          }
          // Gmail login lazmi hai — anonymous user ko bhi login screen dikhegi.
          return StreamBuilder<User?>(
            stream: FirebaseAuth.instance.authStateChanges(),
            builder: (context, s) {
              final u = s.data;
              if (u == null || u.isAnonymous) return const LoginScreen();
              return const Home();
            },
          );
        },
      );
}

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginState();
}

class _LoginState extends State<LoginScreen> {
  bool busy = false;

  Future<void> _gmail() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final googleUser = await GoogleSignIn().signIn();
      if (googleUser == null) return;
      final auth = await googleUser.authentication;
      final cred = GoogleAuthProvider.credential(accessToken: auth.accessToken, idToken: auth.idToken);
      await FirebaseAuth.instance.signInWithCredential(cred);
    } catch (e) {
      if (mounted) toast(context, 'Gmail login nahi hua, dobara try karo');
      debugPrint('GMAIL LOGIN $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: gradientBg(
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                const Text('🎲 Baithak Ludo', textAlign: TextAlign.center, style: TextStyle(fontSize: 38, fontWeight: FontWeight.bold, color: kGold)),
                const SizedBox(height: 8),
                const Text('Doston ke saath Ludo + live voice baithak', textAlign: TextAlign.center, style: TextStyle(color: kMuted)),
                const SizedBox(height: 40),
                const Icon(Icons.person, size: 72, color: kGold),
                const SizedBox(height: 16),
                const Text('Apni Gmail se login karo\nTumhari photo aur naam khud aa jayega', textAlign: TextAlign.center, style: TextStyle(color: kMuted)),
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: busy ? null : _gmail,
                    icon: busy
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.mail),
                    label: const Text('Gmail se login karo'),
                    style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
                  ),
                ),
              ]),
            ),
          ),
        ),
      );
}

int agoraUidOf(String uid) {
  var h = 7;
  for (final c in uid.codeUnits) {
    h = (h * 31 + c) & 0xFFFFFFFF;
  }
  return h % 2147483646 + 1;
}

Map<String, dynamic> _seats0() => {
      for (var i = 0; i < 8; i++) 's$i': {'uid': '', 'locked': false, 'selfMuted': false},
    };

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  final nameC = TextEditingController(), codeC = TextEditingController();
  int played = 0, wins = 0;
  bool busy = false;

  User get user => FirebaseAuth.instance.currentUser!;
  String get photo => user.photoURL ?? '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final sp = await SharedPreferences.getInstance();
    nameC.text = sp.getString('name') ?? cleanName(user.displayName ?? '');
    if (mounted) setState(() {});
    try {
      final d = await FirebaseFirestore.instance.doc('users/${user.uid}').get();
      played = (d.data()?['played'] as num?)?.toInt() ?? 0;
      wins = (d.data()?['wins'] as num?)?.toInt() ?? 0;
      if (mounted) setState(() {});
    } catch (_) {}
  }

  Future<void> _logout() async {
    try { await GoogleSignIn().signOut(); } catch (_) {}
    await FirebaseAuth.instance.signOut();
  }

  Future<String> _createRoom(String name) async {
    final fs = FirebaseFirestore.instance;
    final uid = user.uid;
    final now = DateTime.now().millisecondsSinceEpoch;
    for (var i = 0; i < 8; i++) {
      final rid = randomCode();
      final ref = fs.doc('rooms/$rid');
      final ok = await fs.runTransaction<bool>((tx) async {
        final snap = await tx.get(ref);
        if (snap.exists && mp(snap.data()?['meta'])['status'] != null) return false;
        final seats = _seats0();
        seats['s0'] = {'uid': uid, 'locked': false, 'selfMuted': false};
        tx.set(ref, {
          'meta': {'hostUid': uid, 'status': 'lobby', 'mode': 'classic', 'createdAt': now, 'lastActive': now},
          'players': {uid: {'name': name, 'photo': photo, 'color': 0, 'agoraUid': agoraUidOf(uid), 'hostMuted': false}},
          'seats': seats,
          'presence': {uid: {'online': true, 'ts': now}},
          'chat': <String, dynamic>{},
        });
        return true;
      });
      if (ok) return rid;
    }
    throw Exception('Room nahi bana, dobara try karo');
  }

  Future<String> _joinRoom(String name, String rid) async {
    final fs = FirebaseFirestore.instance;
    final uid = user.uid;
    final now = DateTime.now().millisecondsSinceEpoch;
    final ref = fs.doc('rooms/$rid');
    await fs.runTransaction((tx) async {
      final snap = await tx.get(ref);
      if (!snap.exists) throw Exception('Room nahi mila, code check karo');
      final room = Map<String, dynamic>.from(snap.data()!);
      final meta = Map<String, dynamic>.from(mp(room['meta']));
      final players = Map<String, dynamic>.from(mp(room['players']));
      if (!players.containsKey(uid)) {
        if (meta['status'] == 'playing') throw Exception('Game chal raha hai, naya join nahi ho sakta');
        if (players.length >= 12) throw Exception('Room full hai');
        final used = players.values.map((p) => (mp(p)['color'] as num?)?.toInt()).toSet();
        var color = -1;
        for (final c in [0, 1, 2, 3]) {
          if (!used.contains(c)) { color = c; break; }
        }
        players[uid] = {'name': name, 'photo': photo, 'color': color, 'agoraUid': agoraUidOf(uid), 'hostMuted': false};
      } else {
        final me = Map<String, dynamic>.from(mp(players[uid]));
        me['name'] = name;
        me['photo'] = photo;
        players[uid] = me;
      }
      final presence = Map<String, dynamic>.from(mp(room['presence']));
      presence[uid] = {'online': true, 'ts': now};
      meta['lastActive'] = now;
      tx.update(ref, {'players': players, 'presence': presence, 'meta': meta});
    });
    return rid;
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
      final rid = create ? await _createRoom(name) : await _joinRoom(name, codeC.text.trim().toUpperCase());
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
              Row(children: [
                const Spacer(),
                IconButton(tooltip: 'Logout', icon: const Icon(Icons.logout, color: kMuted), onPressed: busy ? null : _logout),
              ]),
              const Text('🎲 Baithak Ludo', textAlign: TextAlign.center, style: TextStyle(fontSize: 38, fontWeight: FontWeight.bold, color: kGold)),
              const Text('Doston ke saath Ludo + live voice baithak', textAlign: TextAlign.center, style: TextStyle(color: kMuted)),
              if (played > 0) Padding(padding: const EdgeInsets.only(top: 8), child: Text('🏆 $wins jeet / $played games', textAlign: TextAlign.center, style: const TextStyle(color: kMuted))),
              const SizedBox(height: 26),
              Center(child: av(photo, user.displayName ?? '', 92, ring: kGold)),
              const SizedBox(height: 10),
              Text(user.displayName ?? '', textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              Text(user.email ?? '', textAlign: TextAlign.center, style: const TextStyle(color: kMuted, fontSize: 13)),
              const SizedBox(height: 22),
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
