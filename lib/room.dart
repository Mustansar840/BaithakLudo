// lib/room.dart - room controller: realtime state, host engine, presence, voice sync
import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';
import 'core.dart';
import 'voice.dart';

class RoomController extends ChangeNotifier {
  final String roomId;
  late final String me = FirebaseAuth.instance.currentUser!.uid;
  final VoiceService voice = VoiceService();
  final ValueNotifier<Map<String, List<int>>> shown = ValueNotifier({});
  Map st = {};
  int offset = 0;
  bool animating = false;
  bool _disposed = false;
  String? _lastRollKey;
  final _subs = <StreamSubscription>[];
  Timer? _hostTick, _beat;
  DateTime _seen = DateTime.now();
  bool get isHost => st['hostId'] == me;
  Map get players => mp(st['players']);
  int now() => DateTime.now().millisecondsSinceEpoch + offset;
  DatabaseReference get _r => FirebaseDatabase.instance.ref('rooms/$roomId');

  RoomController(this.roomId);

  Future<void> init() async {
    _subs.add(FirebaseDatabase.instance.ref('.info/serverTimeOffset').onValue.listen((e) => offset = (e.snapshot.value as num?)?.toInt() ?? 0));
    _subs.add(_r.onValue.listen(_on, onError: (e) => debugPrint('ROOM $e')));
    _presence();
    _beat = Timer.periodic(const Duration(seconds: 8), (_) => _presence());
    voice.join(roomId);
  }

  void _presence() {
    final ref = _r.child('players/$me/online');
    ref.onDisconnect().set(false);
    ref.set(true);
  }

  void _on(DatabaseEvent e) {
    if (_disposed) return;
    _seen = DateTime.now();
    final v = e.snapshot.value;
    st = v is Map ? v : {};
    _syncVoice();
    if (!animating) _snap();
    if (isHost) _arm();
    notifyListeners();
  }

  void _snap() {
    final m = <String, List<int>>{};
    players.forEach((k, v) => m['$k'] = pawnsOf(v));
    shown.value = m;
  }

  void snapNow() => _snap();
  void _syncVoice() {
    final m = <int, bool>{};
    players.forEach((k, v) {
      final p = mp(v);
      final uid = (p['agoraUid'] as num?)?.toInt();
      if (uid != null) m[uid] = pad(p, 'talk') == true && pad(p, 'online') == true && pad(p, 'muted') != true;
    });
    voice.applyAllowed(m);
  }

  void _arm() {
    _hostTick?.cancel();
    _hostTick = Timer.periodic(const Duration(milliseconds: 300), (_) => _engine());
  }

  Future<void> _engine() async {
    if (_disposed || !isHost) return;
    try {
      if (st['status'] != 'playing') return;
      final t = mp(st['turn']);
      if (t['player'] == null) return;
      final deadline = (t['deadline'] as num?)?.toInt();
      if (deadline == null || now() < deadline) return;
      await fns.httpsCallable('resolveTurn').call({'roomId': roomId});
    } catch (_) {}
  }

  Future<void> act(String name, [Map<String, dynamic> data = const {}]) async {
    try {
      await fns.httpsCallable(name).call({'roomId': roomId, ...data});
    } catch (e) {
      debugPrint('ACT $name $e');
      rethrow;
    }
  }

  String? takeRoll(Map t) {
    final k = '${t['player']}|${t['dice']}|${t['turnStart']}';
    if (k == _lastRollKey) return null;
    _lastRollKey = k;
    return k;
  }

  bool get stale => DateTime.now().difference(_seen).inSeconds > 20;
  @override
  void dispose() {
    _disposed = true;
    for (final s in _subs) {
      s.cancel();
    }
    _hostTick?.cancel();
    _beat?.cancel();
    _r.child('players/$me/online').set(false);
    voice.dispose();
    shown.dispose();
    super.dispose();
  }
}
