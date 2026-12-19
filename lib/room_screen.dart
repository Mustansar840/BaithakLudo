// lib/room_screen.dart - lobby + game + voice seats + chat
import 'dart:async';
import 'dart:math' as math;
import 'package:confetti/confetti.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'board.dart';
import 'core.dart';
import 'room.dart';
import 'voice.dart';

class RoomScreen extends StatefulWidget {
  final String rid;
  const RoomScreen(this.rid, {super.key});
  @override
  State<RoomScreen> createState() => _RSState();
}

class _RSState extends State<RoomScreen> with SingleTickerProviderStateMixin {
  late final RoomState room = RoomState(widget.rid);
  late final AnimationController pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 650))..repeat(reverse: true);
  final ConfettiController conf = ConfettiController(duration: const Duration(seconds: 4));
  final hopPos = ValueNotifier(const Offset(7.5, 7.5)), hopLift = ValueNotifier(0.0);
  final chatC = TextEditingController(), chatScroll = ScrollController();
  String? hopKey, err;
  bool rolling = false, fast = false, chatOpen = true;
  Timer? tick;
  @override
  void initState() {
    super.initState();
    WakelockPlus.enable();
    room.addListener(_changed);
    room.init();
    tick = Timer.periodic(const Duration(milliseconds: 400), (_) {
      if (mounted) _maybeTick();
    });
  }

  @override
  void dispose() {
    tick?.cancel();
    WakelockPlus.disable();
    room.removeListener(_changed);
    room.dispose();
    pulse.dispose();
    conf.dispose();
    chatC.dispose();
    chatScroll.dispose();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    if (room.pending.isNotEmpty && !room.animating) _play();
  }

  Future<void> _play() async {
    room.animating = true;
    while (mounted && room.pending.isNotEmpty) {
      final ev = room.pending.removeAt(0);
      room.processed = ev['_s'] as int;
      if (ev['type'] == 'dice') {
        rolling = true;
        setState(() {});
        Sfx.play('dice');
        await Future.delayed(const Duration(milliseconds: 750));
        rolling = false;
        if (ev['noMove'] == true) toast(context, ev['triple'] == true ? 'Teen 6! 😱 Turn gaya' : 'Koi move nahi 😅');
      } else if (ev['type'] == 'move') {
        await _animMove(ev);
        room.shown = pawnsOf(ev['pawnsAfter']);
      }
      if (mounted) setState(() {});
    }
    room.animating = false;
    if (mounted) setState(() {});
  }

  Future<void> _animMove(Map ev) async {
    final uid = ev['uid'] as String, pi = (ev['pawn'] as num).toInt();
    final col = (mp(room.players[uid])['color'] as num?)?.toInt() ?? 0;
    final path = ints(ev['path']);
    hopKey = '$uid:$pi';
    var from = (ev['from'] as num).toInt();
    for (final step in path) {
      final a = gridPos(col, from, pi), b = gridPos(col, step, pi);
      const n = 7;
      for (var k = 1; k <= n; k++) {
        if (!mounted) return;
        final t = k / n;
        hopPos.value = Offset.lerp(a, b, t)!;
        hopLift.value = math.sin(t * math.pi);
        await Future.delayed(const Duration(milliseconds: 34));
      }
      Sfx.play('step');
      from = step;
    }
    hopLift.value = 0;
    final kills = (ev['kills'] as List?) ?? [];
    if (kills.isNotEmpty) {
      Sfx.play('kill');
      if (mounted) toast(context, '💀 Capture!');
    }
    if (ev['home'] == true) Sfx.play('home');
    if (ev['win'] == true) {
      Sfx.play('win');
      conf.play();
    }
    hopKey = null;
    await Future.delayed(const Duration(milliseconds: 160));
  }

  Future<void> _act(String name, [Map<String, dynamic> d = const {}]) async {
    if (room.busy) return;
    room.busy = true;
    setState(() {});
    try {
      await room.call(name, d);
      err = null;
    } catch (e) {
      err = '$e'.replaceAll('Exception: ', '');
      if (mounted) toast(context, err!);
    }
    room.busy = false;
    if (mounted) setState(() {});
  }

  void _maybeTick() {
    final g = room.game;
    if (g == null || room.meta['status'] != 'playing' || g['phase'] == 'END' || room.pending.isNotEmpty || room.animating) return;
    final now = room.now(), turn = g['turn'], pl = mp(room.players[turn]);
    final off = room.presence[turn]?['online'] == false && now > (g['turnStart'] as num) + 1500;
    final bot = pl['bot'] == true && now > (g['turnStart'] as num) + 1200;
    if (off || bot || now > (g['deadline'] as num) + 300) room.call('tick').catchError((_) => null);
  }

  Future<void> _exit() async {
    try {
      await room.call('leaveRoom');
    } catch (_) {}
    await room.leave();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    if (room.gone) return Scaffold(body: gradientBg(child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [const Text('Room khatam ho gaya', style: TextStyle(fontSize: 18)), const SizedBox(height: 12), FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Back'))]))));
    return Scaffold(body: gradientBg(child: SafeArea(child: Stack(children: [
      Column(children: [_top(), Expanded(child: room.loaded && room.meta['status'] == 'playing' ? _game() : _lobby()), _panel(), _chat()]),
      Align(alignment: Alignment.topCenter, child: ConfettiWidget(confettiController: conf, blastDirectionality: BlastDirectionality.explosive, numberOfParticles: 60, gravity: .25)),
    ]))));
  }

  Widget _top() => Padding(
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 0),
        child: Row(children: [
          IconButton(icon: const Icon(Icons.exit_to_app, color: Colors.white), onPressed: _exit),
          GestureDetector(
            onTap: () {
              Clipboard.setData(ClipboardData(text: widget.rid));
              toast(context, 'Code copy ho gaya');
            },
            child: Container(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6), decoration: BoxDecoration(color: Colors.white10, borderRadius: BorderRadius.circular(20)), child: Text('🔑 ${widget.rid}', style: const TextStyle(fontWeight: FontWeight.bold, letterSpacing: 2))),
          ),
          const Spacer(),
          ValueListenableBuilder<String>(valueListenable: room.voice.status, builder: (_, s, __) => Text(s, style: const TextStyle(color: kMuted, fontSize: 12))),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert, color: Colors.white),
            onSelected: (v) {
              if (v == 'vol') _volDialog();
              if (v == 'help') _help();
            },
            itemBuilder: (_) => const [PopupMenuItem(value: 'vol', child: Text('🔊 Sound volume')), PopupMenuItem(value: 'help', child: Text('❓ Kaise khelein'))],
          ),
        ]),
      );

  void _volDialog() => showDialog(
        context: context,
        builder: (c) => StatefulBuilder(builder: (c, ss) => AlertDialog(
              backgroundColor: kBg1,
              title: const Text('Sound volume'),
              content: Slider(value: Sfx.vol, onChanged: (v) => ss(() => Sfx.vol = v)),
              actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Done'))],
            )),
      );
  void _help() => showDialog(
        context: context,
        builder: (c) => AlertDialog(
          backgroundColor: kBg1,
          title: const Text('Kaise khelein 🎲'),
          content: const Text('6 aane par goti bahar niklegi. Gotiyaan ghuma kar home tak le jao. Star ⭐ safe hai. Dusre ki goti kaatne, 6 laane ya goti home karne par extra turn milta hai. Teen 6 lagataar = turn skip. Fast mode: 2 gotiyaan, koi bhi number par bahar.'),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Samajh gaya'))],
        ),
      );

  Widget _lobby() {
    final ids = room.players.keys.toList();
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Lobby', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
      Text('Code doston ko bhejo: ${widget.rid}', style: const TextStyle(color: kMuted)),
      const SizedBox(height: 12),
      for (final id in ids) _playerRow(id),
      const SizedBox(height: 16),
      if (room.isHost) ...[
        Row(children: [
          const Text('Fast mode (2 goti)'),
          const Spacer(),
          Switch(value: fast, onChanged: (v) => setState(() => fast = v)),
        ]),
        Row(children: [
          Expanded(child: OutlinedButton.icon(onPressed: room.busy ? null : () => _act('addBot'), icon: const Icon(Icons.smart_toy), label: const Text('Bot add karo'))),
          const SizedBox(width: 10),
          Expanded(child: FilledButton.icon(onPressed: room.busy ? null : () => _act('startGame', {'mode': fast ? 'fast' : 'classic'}), icon: const Icon(Icons.play_arrow), label: const Text('Game start'))),
        ]),
      ] else
        const Text('Host ke start karne ka intezaar karo…', style: TextStyle(color: kMuted)),
      if (err != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(err!, style: const TextStyle(color: Colors.redAccent))),
    ]);
  }

  Widget _playerRow(String id) {
    final p = mp(room.players[id]);
    final col = (p['color'] as num?)?.toInt() ?? -1;
    final on = room.presence[id]?['online'] == true;
    return Card(
      color: Colors.white10,
      child: ListTile(
        leading: av((p['avatar'] as num?)?.toInt() ?? 0, 40, ring: col >= 0 ? kColors[col] : null),
        title: Text('${p['name']}${id == room.me ? ' (tum)' : ''}${p['bot'] == true ? ' 🤖' : ''}'),
        subtitle: Text(col >= 0 ? 'Player ${col + 1}' : 'Spectator'),
        trailing: Icon(Icons.circle, size: 12, color: on || p['bot'] == true ? kGreen : Colors.grey),
      ),
    );
  }

  Widget _game() {
    final g = room.game!;
    final side = math.min(MediaQuery.sizeOf(context).width - 16, 520.0);
    final myTurn = g['turn'] == room.me && room.pending.isEmpty && !room.animating;
    final movable = <String>{};
    if (myTurn && g['phase'] == 'MOVE') {
      for (final i in legalMoves(g, room.meta, room.me, (g['dice'] as num).toInt())) {
        movable.add('${room.me}:$i');
      }
    }
    final shown = room.pending.isEmpty ? pawnsOf(g['pawns']) : room.shown;
    return SingleChildScrollView(
      child: Column(children: [
        _turnCard(g),
        SizedBox(
          width: side,
          height: side,
          child: Stack(children: [
            CustomPaint(size: Size(side, side), painter: const BoardPainter()),
            PawnLayer(side: side, players: room.players, shown: shown, hopKey: hopKey, hopPos: hopPos, hopLift: hopLift, movable: movable, pulse: pulse, onTap: (uid, idx) => _act('movePawn', {'pawn': idx})),
          ]),
        ),
        if (g['phase'] == 'END') _endCard(g),
        _grid(),
      ]),
    );
  }

  Widget _turnCard(Map g) {
    final turn = g['turn'] as String?;
    final p = mp(room.players[turn]);
    final col = (p['color'] as num?)?.toInt() ?? 0;
    final myTurn = turn == room.me;
    final canRoll = myTurn && g['phase'] == 'ROLL' && room.pending.isEmpty && !room.animating && !room.busy;
    return Padding(
      padding: const EdgeInsets.all(10),
      child: Row(children: [
        TimerRing(active: g['phase'] != 'END', start: g['turnStart'] as num, deadline: g['deadline'] as num, now: room.now, child: av((p['avatar'] as num?)?.toInt() ?? 0, 46, ring: kColors[col])),
        const SizedBox(width: 10),
        Expanded(child: Text(g['phase'] == 'END' ? '🏆 ${mp(room.players[g['winner']])['name']} jeet gaya!' : myTurn ? (g['phase'] == 'ROLL' ? 'Tumhari baari — dice dabao! 🎲' : 'Goti chuno 👆') : '${p['name']} ki baari…', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold))),
        DiceView(face: rolling ? (DateTime.now().millisecond ~/ 90) % 6 + 1 : room.lastDice, rolling: rolling, glow: canRoll, color: kColors[col], onTap: canRoll ? () => _act('rollDice') : null),
      ]),
    );
  }

  Widget _endCard(Map g) => Padding(
        padding: const EdgeInsets.all(12),
        child: Column(children: [
          Text('🏆 ${mp(room.players[g['winner']])['name']} winner!', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: kGold)),
          const SizedBox(height: 8),
          if (room.isHost) FilledButton.icon(onPressed: room.busy ? null : () => _act('startGame', {'mode': room.fast ? 'fast' : 'classic'}), icon: const Icon(Icons.replay), label: const Text('Phir khelo')),
        ]),
      );

  Widget _grid() {
    final items = room.players.entries.toList()
      ..sort((a, b) {
        final ao = room.presence[a.key]?['online'] == true ? 0 : 1;
        final bo = room.presence[b.key]?['online'] == true ? 0 : 1;
        return ao.compareTo(bo);
      });
    return Padding(
      padding: const EdgeInsets.all(10),
      child: Wrap(spacing: 8, runSpacing: 8, children: [for (final e in items) _chip(e.key)]),
    );
  }

  Widget _chip(String id) {
    final p = mp(room.players[id]);
    final col = (p['color'] as num?)?.toInt() ?? -1;
    final uid = (p['agoraUid'] as num?)?.toInt() ?? -1;
    final turn = room.game?['turn'] == id;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(color: turn ? Colors.white24 : Colors.white10, borderRadius: BorderRadius.circular(24), border: Border.all(color: turn ? kGold : Colors.transparent)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        SpeakingAvatar(uid: uid, speaking: room.voice.speaking, child: av((p['avatar'] as num?)?.toInt() ?? 0, 30, ring: col >= 0 ? kColors[col] : null)),
        const SizedBox(width: 6),
        Text('${p['name']}', style: const TextStyle(fontSize: 13)),
        if (p['hostMuted'] == true) const Icon(Icons.mic_off, size: 14, color: Colors.redAccent),
      ]),
    );
  }

  Widget _panel() {
    final mine = room.mySeat;
    final mySeatData = mine >= 0 ? mp(room.seats['s$mine']) : const {};
    final selfMuted = mySeatData['selfMuted'] == true;
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 4),
      decoration: const BoxDecoration(color: Colors.black26),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          const Text('🎙 Mic seats', style: TextStyle(fontWeight: FontWeight.bold)),
          const Spacer(),
          if (room.isHost) ...[
            IconButton(tooltip: 'Sab seats lock', icon: const Icon(Icons.lock, size: 20), onPressed: () => _act('seat', {'action': 'lockAll'})),
            IconButton(tooltip: 'Sab unlock', icon: const Icon(Icons.lock_open, size: 20), onPressed: () => _act('seat', {'action': 'unlockAll'})),
            IconButton(tooltip: 'Sab mute', icon: const Icon(Icons.mic_off, size: 20), onPressed: () => _act('seat', {'action': 'muteAll'})),
            IconButton(tooltip: 'Sab unmute', icon: const Icon(Icons.mic, size: 20), onPressed: () => _act('seat', {'action': 'unmuteAll'})),
          ],
        ]),
        SizedBox(
          height: 86,
          child: ListView(scrollDirection: Axis.horizontal, children: [for (var i = 0; i < 8; i++) _seat(i)]),
        ),
        Row(children: [
          Expanded(
            child: FilledButton.icon(
              onPressed: mine < 0 ? null : () => room.setSelfMuted(!selfMuted),
              icon: Icon(selfMuted ? Icons.mic_off : Icons.mic),
              label: Text(mine < 0 ? 'Seat lo phir bolo' : selfMuted ? 'Unmute karo' : 'Mute karo'),
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(onPressed: mine < 0 ? null : () => _act('seat', {'action': 'leave'}), icon: const Icon(Icons.event_seat), label: const Text('Seat chhodo')),
        ]),
      ]),
    );
  }

  Widget _seat(int i) {
    final s = mp(room.seats['s$i']);
    final uid = (s['uid'] as String?) ?? '';
    final locked = s['locked'] == true;
    final p = mp(room.players[uid]);
    final aUid = (p['agoraUid'] as num?)?.toInt() ?? -1;
    return GestureDetector(
      onTap: () => _seatTap(i, uid, locked),
      onLongPress: () => _seatMenu(i, uid, locked),
      child: Container(
        width: 72,
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(color: uid == room.me ? Colors.white24 : Colors.white10, borderRadius: BorderRadius.circular(14), border: Border.all(color: uid == room.me ? kGold : Colors.transparent)),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (uid.isEmpty)
            Icon(locked ? Icons.lock : Icons.event_seat_outlined, size: 34, color: locked ? Colors.redAccent : kMuted)
          else
            SpeakingAvatar(uid: aUid, speaking: room.voice.speaking, child: av((p['avatar'] as num?)?.toInt() ?? 0, 36)),
          const SizedBox(height: 3),
          Text(uid.isEmpty ? (locked ? 'Locked' : 'Seat ${i + 1}') : '${p['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11)),
          if (uid.isNotEmpty && (s['selfMuted'] == true || p['hostMuted'] == true)) const Icon(Icons.mic_off, size: 13, color: Colors.redAccent),
        ]),
      ),
    );
  }

  void _seatTap(int i, String uid, bool locked) {
    if (uid.isEmpty && !locked) _act('seat', {'action': 'take', 'idx': i});
  }

  void _seatMenu(int i, String uid, bool locked) {
    if (!room.isHost) return;
    showModalBottomSheet(
      context: context,
      backgroundColor: kBg1,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: Icon(locked ? Icons.lock_open : Icons.lock), title: Text(locked ? 'Seat unlock karo' : 'Seat lock karo'), onTap: () { Navigator.pop(c); _act('seat', {'action': locked ? 'unlock' : 'lock', 'idx': i}); }),
          if (uid.isNotEmpty && uid != room.me) ...[
            ListTile(leading: const Icon(Icons.mic_off), title: const Text('Host mute'), onTap: () { Navigator.pop(c); _act('seat', {'action': 'hostMute', 'target': uid}); }),
            ListTile(leading: const Icon(Icons.mic), title: const Text('Host unmute'), onTap: () { Navigator.pop(c); _act('seat', {'action': 'hostUnmute', 'target': uid}); }),
            ListTile(leading: const Icon(Icons.event_seat), title: const Text('Seat se hatao'), onTap: () { Navigator.pop(c); _act('seat', {'action': 'removeFromSeat', 'target': uid}); }),
            ListTile(leading: const Icon(Icons.block, color: Colors.redAccent), title: const Text('Room se kick karo', style: TextStyle(color: Colors.redAccent)), onTap: () { Navigator.pop(c); _act('seat', {'action': 'kick', 'target': uid}); }),
          ],
        ]),
      ),
    );
  }

  Widget _chat() {
    final msgs = room.chat.entries.toList()..sort((a, b) => a.key.compareTo(b.key));
    return Container(
      decoration: const BoxDecoration(color: Colors.black38),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        InkWell(
          onTap: () => setState(() => chatOpen = !chatOpen),
          child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6), child: Row(children: [const Text('💬 Chat', style: TextStyle(fontWeight: FontWeight.bold)), const Spacer(), Icon(chatOpen ? Icons.expand_more : Icons.expand_less)])),
        ),
        if (chatOpen)
          SizedBox(
            height: 110,
            child: ListView.builder(
              controller: chatScroll,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              itemCount: msgs.length,
              itemBuilder: (_, i) {
                final m = mp(msgs[i].value);
                return Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Text('${kAvatars[((m['avatar'] as num?)?.toInt() ?? 0) % kAvatars.length]} ${m['name']}: ${m['text']}', style: const TextStyle(fontSize: 13)));
              },
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
          child: Row(children: [
            Expanded(child: TextField(controller: chatC, maxLength: 200, decoration: const InputDecoration(hintText: 'Message likho…', counterText: '', isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(24)))))),
            IconButton(icon: const Icon(Icons.send, color: kGold), onPressed: () {
              final t = chatC.text.trim();
              if (t.isEmpty) return;
              chatC.clear();
              room.send(t);
            }),
          ]),
        ),
      ]),
    );
  }
}
