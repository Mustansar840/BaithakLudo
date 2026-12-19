// lib/room.dart - RoomState: realtime room state, presence, events, voice sync
// NOTE: Claude chat ka room.dart (RoomController) room_screen.dart ke
// RoomState API se match nahi karta tha, is liye RoomState yahan
// functions/index.js ke data model (meta/players/seats/presence/game/
// events/chat) ke mutabiq implement kiya gaya hai.
import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';
import 'core.dart';
import 'voice.dart';

class RoomState extends ChangeNotifier {
  final String rid;
  late final String me = FirebaseAuth.instance.currentUser!.uid;
  final VoiceService voice = VoiceService();
  Map meta = {}, players = {}, seats = {}, presence = {}, chat = {};
  Map? game;
  Map<String, List<int>> shown = {};
  final List<Map> pending = [];
  int processed = 0;
  bool busy = false, animating = false, loaded = false, gone = false;
  int _offset = 0;
  bool _disposed = false;
  final _subs = <StreamSubscription>[];
  Timer? _beat;
  RoomState(this.rid);
  DatabaseReference get _r => FirebaseDatabase.instance.ref('rooms/$rid');
  bool get isHost => meta['hostUid'] == me;
  bool get fast => meta['mode'] == 'fast';
  int get gseq => (game?['seq'] as num?)?.toInt() ?? 0;
  int get lastDice {
    final d = (game?['dice'] as num?)?.toInt() ?? 0;
    return d >= 1 && d <= 6 ? d : 1;
  }

  int get mySeat {
    for (var i = 0; i < 8; i++) {
      if (mp(seats['s$i'])['uid'] == me) return i;
    }
    return -1;
  }

  int now() => DateTime.now().millisecondsSinceEpoch + _offset;

  Future<void> init() async {
    _subs.add(FirebaseDatabase.instance.ref('.info/serverTimeOffset').onValue.listen((e) => _offset = (e.snapshot.value as num?)?.toInt() ?? 0));
    _subs.add(_r.onValue.listen(_on, onError: (e) => debugPrint('ROOM $e')));
    _presence();
    _beat = Timer.periodic(const Duration(seconds: 20), (_) => _presence());
    voice.join(rid);
  }

  void _presence() {
    if (_disposed) return;
    final ref = _r.child('presence/$me');
    ref.onDisconnect().update({'online': false, 'ts': ServerValue.timestamp});
    ref.update({'online': true, 'ts': ServerValue.timestamp});
  }

  void _on(DatabaseEvent e) {
    if (_disposed) return;
    final v = e.snapshot.value;
    loaded = true;
    if (v is! Map || v['meta'] == null) {
      gone = true;
      notifyListeners();
      return;
    }
    meta = mp(v['meta']);
    players = mp(v['players']);
    seats = mp(v['seats']);
    presence = mp(v['presence']);
    chat = mp(v['chat']);
    game = v['game'] is Map ? mp(v['game']) : null;
    if (gseq < processed) {
      processed = 0;
      pending.clear();
    }
    final evs = mp(v['events']);
    final keys = evs.keys.map((k) => '$k').toList()..sort();
    for (final k in keys) {
      final seq = int.tryParse(k) ?? 0;
      if (seq > processed && !pending.any((p) => p['_s'] == seq)) {
        pending.add({...mp(evs[k]), '_s': seq});
      }
    }
    pending.sort((a, b) => (a['_s'] as int).compareTo(b['_s'] as int));
    if (pending.isEmpty && !animating && game != null) shown = pawnsOf(game!['pawns']);
    _syncVoice();
    notifyListeners();
  }

  void _syncVoice() {
    final allowed = <int, bool>{};
    seats.forEach((k, v) {
      final s = mp(v);
      final uid = s['uid'] as String?;
      if (uid == null || uid.isEmpty) return;
      final p = mp(players[uid]);
      final aUid = (p['agoraUid'] as num?)?.toInt();
      if (aUid == null) return;
      allowed[aUid] = s['selfMuted'] != true && p['hostMuted'] != true && mp(presence[uid])['online'] == true;
    });
    voice.applyAllowed(allowed);
    final mine = mySeat;
    final selfMuted = mine >= 0 && mp(seats['s$mine'])['selfMuted'] == true;
    final hostMuted = mp(players[me])['hostMuted'] == true;
    voice.setTalk(mine >= 0 && !selfMuted && !hostMuted);
  }

  Future<dynamic> call(String name, [Map<String, dynamic> data = const {}]) async {
    final r = await fns.httpsCallable(name).call({'roomId': rid, ...data});
    return r.data;
  }

  Future<void> send(String text) async {
    final p = mp(players[me]);
    await _r.child('chat').push().set({
      'uid': me,
      'name': p['name'] ?? 'Player',
      'avatar': p['avatar'] ?? 0,
      'text': text.length > 200 ? text.substring(0, 200) : text,
      'ts': ServerValue.timestamp,
    });
  }

  Future<void> setSelfMuted(bool v) async {
    final mine = mySeat;
    if (mine < 0) return;
    await _r.child('seats/s$mine/selfMuted').set(v);
    await voice.setTalk(!v);
  }

  Future<void> leave() async {
    _beat?.cancel();
    try {
      await _r.child('presence/$me').update({'online': false, 'ts': ServerValue.timestamp});
    } catch (_) {}
    await voice.dispose();
  }

  @override
  void dispose() {
    _disposed = true;
    for (final s in _subs) {
      s.cancel();
    }
    _beat?.cancel();
    voice.dispose();
    super.dispose();
  }
}
