// lib/room.dart - RoomState: Firestore room state + client-side game engine
// v3.2: Cloud Functions / RTDB hata diye. Wahi data model
// (meta/players/seats/presence/game/events/chat) ab ek Firestore doc
// rooms/{rid} mein hai aur har action transaction se chalta hai —
// functions deploy/Blaze ki zaroorat nahi, NOT_FOUND error khatam.
import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'core.dart';
import 'voice.dart';

const _turnMs = 30000;

Map<String, dynamic> _deep(Map v) =>
    Map<String, dynamic>.from(jsonDecode(jsonEncode(v)) as Map);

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
  bool _disposed = false;
  final _subs = <StreamSubscription>[];
  Timer? _beat;
  final _rng = Random.secure();
  RoomState(this.rid);

  DocumentReference<Map<String, dynamic>> get _r =>
      FirebaseFirestore.instance.doc('rooms/$rid');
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

  int now() => DateTime.now().millisecondsSinceEpoch;

  Future<void> init() async {
    _subs.add(_r.snapshots().listen(_on, onError: (e) => debugPrint('ROOM $e')));
    _presence();
    _beat = Timer.periodic(const Duration(seconds: 20), (_) => _presence());
    voice.join(rid, agoraUid: (mp(players[me])['agoraUid'] as num?)?.toInt() ?? 0);
  }

  void _presence() {
    if (_disposed) return;
    _r.update({'presence.$me': {'online': true, 'ts': now()}}).catchError((_) {});
  }

  void _on(DocumentSnapshot<Map<String, dynamic>> snap) {
    if (_disposed) return;
    final v = snap.data();
    loaded = true;
    if (v == null || v['meta'] == null) {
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

  // ---------- client-side engine (functions/index.js ka Dart version) ----------
  Future<dynamic> call(String name, [Map<String, dynamic> data = const {}]) async {
    final fs = FirebaseFirestore.instance;
    String? winner;
    List<String> order = [];
    final result = await fs.runTransaction<dynamic>((tx) async {
      final snap = await tx.get(_r);
      if (!snap.exists) throw Exception('Room nahi mila');
      final room = _deep(snap.data()!);
      final out = _apply(room, name, data);
      (room['meta'] as Map)['lastActive'] = now();
      tx.set(_r, room);
      final g = mp(room['game']);
      if (g['phase'] == 'END' && (g['winner'] as String? ?? '').isNotEmpty) {
        winner = g['winner'] as String;
        order = ((g['order'] as List?) ?? []).map((e) => '$e').toList();
      }
      return out;
    });
    if (winner != null && name == 'movePawn') _recordStats(order, winner!);
    return result;
  }

  Future<void> _recordStats(List<String> order, String winner) async {
    try {
      final fs = FirebaseFirestore.instance;
      final batch = fs.batch();
      for (final id in order) {
        if (mp(players[id])['bot'] == true) continue;
        batch.set(fs.doc('users/$id'),
            {'played': FieldValue.increment(1), 'wins': FieldValue.increment(id == winner ? 1 : 0)},
            SetOptions(merge: true));
      }
      await batch.commit();
    } catch (_) {}
  }

  Map _players(Map room) => room['players'] as Map;
  Map _meta(Map room) => room['meta'] as Map;
  Map _seats(Map room) => room['seats'] as Map;

  void _needPlayer(Map room) {
    if (!_players(room).containsKey(me)) throw Exception('Tum is room mein nahi ho');
  }

  int _freeColor(Map room) {
    final used = _players(room).values.map((p) => (mp(p)['color'] as num?)?.toInt()).toSet();
    for (final c in [0, 1, 2, 3]) {
      if (!used.contains(c)) return c;
    }
    return -1;
  }

  List<String> _orderOf(Map room) {
    final list = _players(room).entries.where((e) => ((mp(e.value)['color'] as num?)?.toInt() ?? -1) >= 0).toList()
      ..sort((a, b) => (mp(a.value)['color'] as num).compareTo(mp(b.value)['color'] as num));
    return list.map((e) => '${e.key}').toList();
  }

  List<int> _legal(Map room, String uid, int dice) {
    final g = mp(room['game']);
    final fastMode = _meta(room)['mode'] == 'fast';
    final arr = ints(mp(g['pawns'])[uid]);
    final r = <int>[];
    for (var i = 0; i < arr.length; i++) {
      final p = arr[i];
      if (p == -1) {
        if (dice == 6 || fastMode) r.add(i);
      } else if (p < 56 && p + dice <= 56) {
        r.add(i);
      }
    }
    return r;
  }

  void _ev(Map room, Map e) {
    final g = room['game'] as Map;
    g['seq'] = ((g['seq'] as num?)?.toInt() ?? 0) + 1;
    room['events'] = mp(room['events']).isEmpty && room['events'] is! Map ? <String, dynamic>{} : room['events'];
    (room['events'] as Map)[(g['seq'] as int).toString().padLeft(6, '0')] = e;
  }

  void _nextTurn(Map room, bool extra) {
    final g = room['game'] as Map;
    final order = ((g['order'] as List?) ?? []).map((e) => '$e').toList();
    if (!extra) {
      var i = order.indexOf(g['turn']);
      for (var k = 0; k < order.length; k++) {
        i = (i + 1) % order.length;
        if (ints(mp(g['pawns'])[order[i]]).any((p) => p < 56)) break;
      }
      g['turn'] = order[i];
      g['sixes'] = 0;
    }
    g['phase'] = 'ROLL';
    g['dice'] = 0;
    g['turnStart'] = now();
    g['deadline'] = now() + _turnMs;
  }

  int _doRoll(Map room, String uid) {
    final g = room['game'] as Map;
    final dice = 1 + _rng.nextInt(6);
    g['dice'] = dice;
    g['sixes'] = dice == 6 ? ((g['sixes'] as num?)?.toInt() ?? 0) + 1 : 0;
    final triple = (g['sixes'] as int) >= 3;
    final moves = triple ? <int>[] : _legal(room, uid, dice);
    _ev(room, {'type': 'dice', 'uid': uid, 'dice': dice, 'noMove': moves.isEmpty, 'triple': triple});
    if (moves.isEmpty) {
      _nextTurn(room, false);
    } else {
      g['phase'] = 'MOVE';
      g['turnStart'] = now();
      g['deadline'] = now() + _turnMs;
    }
    return dice;
  }

  void _doMove(Map room, String uid, int pawn) {
    final g = room['game'] as Map;
    final dice = (g['dice'] as num).toInt();
    final pawns = g['pawns'] as Map;
    final arr = ints(pawns[uid]);
    final from = arr[pawn];
    final to = from == -1 ? 0 : from + dice;
    final path = <int>[];
    if (from == -1) {
      path.add(0);
    } else {
      for (var p = from + 1; p <= to; p++) path.add(p);
    }
    arr[pawn] = to;
    pawns[uid] = arr;
    final kills = <String>[];
    if (to >= 0 && to <= 50) {
      final gp = (kOff[(mp(_players(room)[uid])['color'] as num).toInt()] + to) % 52;
      if (!kSafe.contains(gp)) {
        for (final e in _players(room).entries) {
          final id = '${e.key}';
          final p = mp(e.value);
          if (id == uid || ((p['color'] as num?)?.toInt() ?? -1) < 0 || pawns[id] == null) continue;
          final other = ints(pawns[id]);
          var changed = false;
          for (var qi = 0; qi < other.length; qi++) {
            final q = other[qi];
            if (q >= 0 && q <= 50 && (kOff[(p['color'] as num).toInt()] + q) % 52 == gp) {
              other[qi] = -1;
              kills.add(id);
              changed = true;
            }
          }
          if (changed) pawns[id] = other;
        }
      }
    }
    final home = to == 56;
    final win = arr.every((p) => p == 56);
    _ev(room, {'type': 'move', 'uid': uid, 'pawn': pawn, 'from': from, 'path': path, 'kills': kills, 'home': home, 'win': win, 'pawnsAfter': _deep(pawns)});
    if (win) {
      g['phase'] = 'END';
      g['winner'] = uid;
      _meta(room)['status'] = 'ended';
    } else {
      _nextTurn(room, dice == 6 || kills.isNotEmpty || home);
    }
  }

  Map _gameOf(Map room) {
    if (_meta(room)['status'] != 'playing' || room['game'] == null) throw Exception('Game nahi chal raha');
    _needPlayer(room);
    return room['game'] as Map;
  }

  dynamic _apply(Map room, String name, Map<String, dynamic> data) {
    final meta = _meta(room);
    final players = _players(room);
    final seats = _seats(room);
    final isHost = meta['hostUid'] == me;
    int seatOf(String u) {
      for (var i = 0; i < 8; i++) {
        if (mp(seats['s$i'])['uid'] == u) return i;
      }
      return -1;
    }

    switch (name) {
      case 'leaveRoom':
        final presence = Map<String, dynamic>.from(mp(room['presence']));
        final myPres = Map<String, dynamic>.from(mp(presence[me]));
        myPres['online'] = false;
        myPres['ts'] = now();
        presence[me] = myPres;
        room['presence'] = presence;
        for (var i = 0; i < 8; i++) {
          if (mp(seats['s$i'])['uid'] == me) {
            seats['s$i'] = {'uid': '', 'locked': mp(seats['s$i'])['locked'] == true, 'selfMuted': false};
          }
        }
        if (meta['status'] != 'playing') players.remove(me);
        if (meta['hostUid'] == me) {
          final others = players.keys.where((x) => x != me && mp(players[x])['bot'] != true).toList();
          if (others.isNotEmpty) meta['hostUid'] = others.first;
        }
        return {'ok': true};
      case 'addBot':
        if (!isHost) throw Exception('Sirf host bot add kar sakta hai');
        if (meta['status'] == 'playing') throw Exception('Game chal raha hai');
        final color = _freeColor(room);
        if (color < 0) throw Exception('4 players poore hain');
        final botId = 'bot$color';
        players[botId] = {'name': 'Bot ${color + 1}', 'photo': '', 'color': color, 'agoraUid': 0, 'hostMuted': true, 'bot': true};
        final presence = Map<String, dynamic>.from(mp(room['presence']));
        presence[botId] = {'online': true, 'ts': now()};
        room['presence'] = presence;
        return {'ok': true};
      case 'startGame':
        if (!isHost) throw Exception('Sirf host start kar sakta hai');
        final order = _orderOf(room);
        if (order.length < 2) throw Exception('Kam se kam 2 players chahiye (bot add karo)');
        meta['mode'] = data['mode'] == 'fast' ? 'fast' : 'classic';
        meta['status'] = 'playing';
        final n = meta['mode'] == 'fast' ? 2 : 4;
        room['game'] = {
          'order': order,
          'pawns': {for (final id in order) id: List.filled(n, -1)},
          'turn': order[0], 'phase': 'ROLL', 'dice': 0, 'sixes': 0, 'seq': 0,
          'winner': '', 'turnStart': now(), 'deadline': now() + _turnMs,
        };
        room['events'] = <String, dynamic>{};
        return {'ok': true};
      case 'rollDice':
        final g = _gameOf(room);
        if (g['turn'] != me || g['phase'] != 'ROLL') throw Exception('Tumhari baari nahi');
        return {'dice': _doRoll(room, me)};
      case 'movePawn':
        final g = _gameOf(room);
        if (g['turn'] != me || g['phase'] != 'MOVE') throw Exception('Tumhari baari nahi');
        final pawn = (data['pawn'] as num?)?.toInt() ?? -1;
        if (!_legal(room, me, (g['dice'] as num).toInt()).contains(pawn)) throw Exception('Ye goti nahi chal sakti');
        _doMove(room, me, pawn);
        return {'ok': true};
      case 'tick':
        _needPlayer(room);
        final g = room['game'];
        if (g == null || meta['status'] != 'playing' || mp(g)['phase'] == 'END') return {'ok': true};
        final game = g as Map;
        final turn = '${game['turn']}';
        final p = mp(players[turn]);
        final pres = mp(mp(room['presence'])[turn]);
        final offline = pres['online'] == false && now() > (game['turnStart'] as num) + 1500;
        final bot = p['bot'] == true && now() > (game['turnStart'] as num) + 1200;
        final timedOut = now() > (game['deadline'] as num) + 300;
        if (!offline && !bot && !timedOut) return {'ok': true};
        if (game['phase'] == 'ROLL') {
          if (bot || offline) {
            _doRoll(room, turn);
          } else {
            _ev(room, {'type': 'dice', 'uid': turn, 'dice': 0, 'noMove': true, 'timeout': true});
            _nextTurn(room, false);
          }
        }
        if (game['phase'] == 'MOVE' && game['turn'] == turn) {
          final moves = _legal(room, turn, (game['dice'] as num).toInt());
          if (moves.isNotEmpty) {
            _doMove(room, turn, moves[_rng.nextInt(moves.length)]);
          } else {
            _nextTurn(room, false);
          }
        }
        return {'ok': true};
      case 'seat':
        _needPlayer(room);
        final a = data['action'];
        final idx = (data['idx'] as num?)?.toInt() ?? -1;
        final target = '${data['target'] ?? ''}';
        void needHost() { if (!isHost) throw Exception('Sirf host kar sakta hai'); }
        void validIdx() { if (idx < 0 || idx >= 8) throw Exception('Seat ghalat hai'); }
        Map emptySeat(bool locked) => {'uid': '', 'locked': locked, 'selfMuted': false};
        if (a == 'take') {
          validIdx();
          final s = mp(seats['s$idx']);
          if (s['locked'] == true) throw Exception('Seat locked hai');
          if ((s['uid'] as String? ?? '').isNotEmpty && s['uid'] != me) throw Exception('Seat bhari hai');
          final old = seatOf(me);
          if (old >= 0 && old != idx) seats['s$old'] = emptySeat(mp(seats['s$old'])['locked'] == true);
          seats['s$idx'] = {'uid': me, 'locked': false, 'selfMuted': false};
        } else if (a == 'leave') {
          final i = seatOf(me);
          if (i >= 0) seats['s$i'] = emptySeat(mp(seats['s$i'])['locked'] == true);
        } else if (a == 'lock' || a == 'unlock') {
          needHost(); validIdx();
          final s = Map<String, dynamic>.from(mp(seats['s$idx']));
          s['locked'] = a == 'lock';
          seats['s$idx'] = s;
        } else if (a == 'lockAll' || a == 'unlockAll') {
          needHost();
          final hs = seatOf('${meta['hostUid']}');
          for (var i = 0; i < 8; i++) {
            if (i == hs) continue;
            final s = Map<String, dynamic>.from(mp(seats['s$i']));
            s['locked'] = a == 'lockAll';
            seats['s$i'] = s;
          }
        } else if (a == 'muteAll' || a == 'unmuteAll') {
          needHost();
          for (final id in players.keys) {
            if (id == me) continue;
            final p = Map<String, dynamic>.from(mp(players[id]));
            p['hostMuted'] = a == 'muteAll';
            players[id] = p;
          }
        } else if (a == 'hostMute' || a == 'hostUnmute') {
          needHost();
          if (players.containsKey(target)) {
            final p = Map<String, dynamic>.from(mp(players[target]));
            p['hostMuted'] = a == 'hostMute';
            players[target] = p;
          }
        } else if (a == 'removeFromSeat') {
          needHost();
          final i = seatOf(target);
          if (i >= 0) seats['s$i'] = emptySeat(mp(seats['s$i'])['locked'] == true);
        } else if (a == 'kick') {
          needHost();
          if (target == me) throw Exception('Khud ko kick nahi kar sakte');
          final i = seatOf(target);
          if (i >= 0) seats['s$i'] = emptySeat(mp(seats['s$i'])['locked'] == true);
          players.remove(target);
          final presence = Map<String, dynamic>.from(mp(room['presence']));
          presence[target] = {'online': false, 'ts': now()};
          room['presence'] = presence;
        } else {
          throw Exception('Action ghalat hai');
        }
        return {'ok': true};
      default:
        throw Exception('Action ghalat hai');
    }
  }

  Future<void> send(String text) async {
    final p = mp(players[me]);
    final key = '${now()}_$me';
    await _r.update({
      'chat.$key': {
        'uid': me,
        'name': p['name'] ?? 'Player',
        'photo': p['photo'] ?? '',
        'text': text.length > 200 ? text.substring(0, 200) : text,
        'ts': now(),
      }
    });
  }

  Future<void> setSelfMuted(bool v) async {
    final mine = mySeat;
    if (mine < 0) return;
    await _r.update({'seats.s$mine.selfMuted': v});
    await voice.setTalk(!v);
  }

  Future<void> leave() async {
    _beat?.cancel();
    try {
      await _r.update({'presence.$me': {'online': false, 'ts': now()}});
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
