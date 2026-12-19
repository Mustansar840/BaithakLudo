// lib/board.dart - board painter, pawns, dice, timer ring
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'core.dart';

/// Person avatar: Gmail photo ho to photo, warna naam ka pehla harf / person icon.
/// Emoji avatar khatam.
Widget av(String? photo, String name, double size, {Color? ring}) {
  final hasPhoto = photo != null && photo.isNotEmpty;
  final initial = name.trim().isEmpty ? '' : name.trim()[0].toUpperCase();
  return Container(
    width: size,
    height: size,
    decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: ring ?? Colors.white54, width: 2)),
    child: CircleAvatar(
      radius: size / 2,
      backgroundColor: const Color(0xFF3A3468),
      backgroundImage: hasPhoto ? NetworkImage(photo) : null,
      onBackgroundImageError: hasPhoto ? (_, __) {} : null,
      child: hasPhoto
          ? null
          : (initial.isNotEmpty
              ? Text(initial, style: TextStyle(fontSize: size * .42, fontWeight: FontWeight.bold, color: Colors.white))
              : Icon(Icons.person, size: size * .55, color: Colors.white)),
    ),
  );
}

class BoardPainter extends CustomPainter {
  const BoardPainter();
  void _star(Canvas c, Offset o, double r) {
    final p = Path();
    for (var i = 0; i < 10; i++) {
      final a = -math.pi / 2 + i * math.pi / 5, rr = i.isEven ? r : r * .45;
      final pt = o + Offset(math.cos(a) * rr, math.sin(a) * rr);
      i == 0 ? p.moveTo(pt.dx, pt.dy) : p.lineTo(pt.dx, pt.dy);
    }
    p.close();
    c.drawPath(p, Paint()..color = const Color(0xFF9E9E9E));
  }

  @override
  void paint(Canvas c, Size s) {
    final u = s.width / 15;
    c.drawRRect(RRect.fromRectAndRadius(Offset.zero & s, const Radius.circular(10)), Paint()..color = const Color(0xFFFFF8E1));
    for (var i = 0; i < 4; i++) {
      final y = kYard[i];
      c.drawRect(Rect.fromLTWH(y[0] * u, y[1] * u, 6 * u, 6 * u), Paint()..color = kColors[i]);
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH((y[0] + 1) * u, (y[1] + 1) * u, 4 * u, 4 * u), Radius.circular(u * .5)), Paint()..color = Colors.white);
      for (var k = 0; k < 4; k++) {
        final o = Offset((y[0] + (k % 2 == 0 ? 2 : 4)) * u, (y[1] + (k < 2 ? 2 : 4)) * u);
        c.drawCircle(o, u * .55, Paint()..color = kColors[i].withAlpha(90));
        c.drawCircle(o, u * .55, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.2..color = kColors[i]);
      }
    }
    final line = Paint()..style = PaintingStyle.stroke..color = const Color(0xFFBDBDBD)..strokeWidth = .7;
    for (var i = 0; i < 52; i++) {
      final t = kTrack[i], r = Rect.fromLTWH(t[0] * u, t[1] * u, u, u);
      var col = Colors.white;
      for (var k = 0; k < 4; k++) {
        if (i == kOff[k]) col = kColors[k];
      }
      c.drawRect(r, Paint()..color = col);
      c.drawRect(r, line);
      if (kSafe.contains(i) && !kOff.contains(i)) _star(c, r.center, u * .32);
    }
    for (var k = 0; k < 4; k++) {
      for (final l in lane(k)) {
        final r = Rect.fromLTWH(l[0] * u, l[1] * u, u, u);
        c.drawRect(r, Paint()..color = kColors[k]);
        c.drawRect(r, line);
      }
    }
    final tl = Offset(6 * u, 6 * u), tr = Offset(9 * u, 6 * u), br = Offset(9 * u, 9 * u), bl = Offset(6 * u, 9 * u), m = Offset(7.5 * u, 7.5 * u);
    void tri(Offset a, Offset b, Color col) => c.drawPath(Path()..moveTo(a.dx, a.dy)..lineTo(b.dx, b.dy)..lineTo(m.dx, m.dy)..close(), Paint()..color = col);
    tri(tl, bl, kColors[0]);
    tri(tl, tr, kColors[1]);
    tri(tr, br, kColors[2]);
    tri(bl, br, kColors[3]);
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

class PawnPainter extends CustomPainter {
  final Color col;
  final double lift, pulse;
  final String label;
  PawnPainter(this.col, this.lift, this.pulse, this.label);
  @override
  void paint(Canvas c, Size s) {
    final w = s.width, h = s.height, cx = w / 2, base = h * .86;
    c.drawOval(Rect.fromCenter(center: Offset(cx, base + h * .02), width: w * .72, height: h * .14), Paint()..color = Colors.black38);
    if (pulse > 0) {
      c.drawCircle(Offset(cx, base - h * .2), w * (.55 + .1 * pulse), Paint()..style = PaintingStyle.stroke..strokeWidth = 2.5..color = Colors.white.withAlpha(210));
    }
    c.save();
    c.translate(0, -lift);
    final body = Path()
      ..moveTo(cx - w * .34, base)
      ..quadraticBezierTo(cx - w * .1, base - h * .35, cx - w * .12, base - h * .5)
      ..lineTo(cx + w * .12, base - h * .5)
      ..quadraticBezierTo(cx + w * .1, base - h * .35, cx + w * .34, base)
      ..close();
    c.drawPath(body, Paint()..color = col);
    c.drawPath(body, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.5..color = Colors.white);
    final hc = Offset(cx, base - h * .62), hr = w * .26;
    c.drawCircle(hc, hr, Paint()..shader = RadialGradient(center: const Alignment(-.3, -.4), colors: [Color.lerp(col, Colors.white, .55)!, col, Color.lerp(col, Colors.black, .25)!]).createShader(Rect.fromCircle(center: hc, radius: hr)));
    c.drawCircle(hc, hr, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.5..color = Colors.white);
    c.drawCircle(hc + Offset(-hr * .35, -hr * .4), hr * .22, Paint()..color = Colors.white.withAlpha(110));
    final tp = TextPainter(text: TextSpan(text: label, style: TextStyle(color: col.computeLuminance() > .5 ? Colors.black87 : Colors.white, fontSize: w * .3, fontWeight: FontWeight.bold)), textDirection: TextDirection.ltr)..layout();
    tp.paint(c, hc + Offset(-tp.width / 2, -tp.height / 2 + hr * .1));
    c.restore();
  }

  @override
  bool shouldRepaint(covariant PawnPainter o) => true;
}

class _It {
  final String uid;
  final int idx, col, pos;
  _It(this.uid, this.idx, this.col, this.pos);
  String get key => '$uid:$idx';
}

class PawnLayer extends StatelessWidget {
  final double side;
  final Map players;
  final Map<String, List<int>> shown;
  final String? hopKey;
  final ValueNotifier<Offset> hopPos;
  final ValueNotifier<double> hopLift;
  final Set<String> movable;
  final Animation<double> pulse;
  final void Function(String uid, int idx) onTap;
  const PawnLayer({super.key, required this.side, required this.players, required this.shown, required this.hopKey, required this.hopPos, required this.hopLift, required this.movable, required this.pulse, required this.onTap});
  Widget _pawn(double u, Offset c, double sc, _It it, double lift, bool mv) {
    final w = u * .95 * sc, h = u * 1.15 * sc;
    Widget body(double p) => CustomPaint(size: Size(w, h), painter: PawnPainter(kColors[it.col], lift * u * .6 * sc, p, '${it.idx + 1}'));
    return Positioned(left: c.dx * u - w / 2, top: c.dy * u - h * .86, width: w, height: h, child: mv ? GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => onTap(it.uid, it.idx), child: AnimatedBuilder(animation: pulse, builder: (_, __) => body(pulse.value + .01))) : body(0));
  }

  @override
  Widget build(BuildContext context) {
    final u = side / 15;
    final groups = <String, List<_It>>{};
    _It? hop;
    shown.forEach((id, arr) {
      final col = (mp(players[id])['color'] as num?)?.toInt() ?? 0;
      for (var i = 0; i < arr.length; i++) {
        final it = _It(id, i, col, arr[i]);
        if (it.key == hopKey) {
          hop = it;
          continue;
        }
        final p = gridPos(col, arr[i], i);
        (groups[arr[i] < 0 ? 'y$col$i' : '${p.dx},${p.dy}'] ??= []).add(it);
      }
    });
    final kids = <Widget>[], top = <Widget>[];
    groups.forEach((_, g) {
      final n = g.length;
      final List<List<double>> t = n == 1 ? [[0, 0, 1]] : n == 2 ? [[-.22, 0, .8], [.22, 0, .8]] : [[-.2, -.2, .62], [.2, -.2, .62], [-.2, .2, .62], [.2, .2, .62]];
      for (var k = 0; k < n; k++) {
        final it = g[k], o = t[k % t.length], mv = movable.contains(it.key);
        (mv ? top : kids).add(_pawn(u, gridPos(it.col, it.pos, it.idx) + Offset(o[0], o[1]), o[2], it, 0, mv));
      }
      if (n > 1 && g[0].pos >= 0) {
        final p = gridPos(g[0].col, g[0].pos, g[0].idx);
        kids.add(Positioned(left: (p.dx + .2) * u, top: (p.dy - .8) * u, child: IgnorePointer(child: Container(padding: const EdgeInsets.symmetric(horizontal: 4), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8), border: Border.all(color: Colors.black26)), child: Text('×$n', style: TextStyle(fontSize: u * .38, fontWeight: FontWeight.bold, color: Colors.black87))))));
      }
    });
    final h = hop;
    if (h != null) {
      top.add(AnimatedBuilder(animation: Listenable.merge([hopPos, hopLift]), builder: (_, __) => _pawn(u, hopPos.value, 1 + .25 * hopLift.value, h, hopLift.value, false)));
    }
    return SizedBox.expand(child: Stack(children: [...kids, ...top]));
  }
}

class DiceView extends StatefulWidget {
  final int face;
  final bool rolling, glow;
  final Color color;
  final VoidCallback? onTap;
  const DiceView({super.key, required this.face, required this.rolling, required this.glow, required this.color, this.onTap});
  @override
  State<DiceView> createState() => _DiceState();
}

class _DiceState extends State<DiceView> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));
  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.rolling && !c.isAnimating) c.repeat();
    if (!widget.rolling && c.isAnimating) c.stop();
    return GestureDetector(
      onTap: widget.onTap,
      child: AnimatedBuilder(
        animation: c,
        builder: (_, child) => Transform.rotate(angle: widget.rolling ? math.sin(c.value * 2 * math.pi) * .4 : 0, child: child),
        child: Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Colors.white, Color(0xFFE0E0E0)]), border: Border.all(color: widget.glow ? kGold : widget.color, width: widget.glow ? 3 : 2), boxShadow: [if (widget.glow) BoxShadow(color: kGold.withAlpha(200), blurRadius: 14, spreadRadius: 2)]),
          child: CustomPaint(painter: _Pips(widget.face)),
        ),
      ),
    );
  }
}

class _Pips extends CustomPainter {
  final int f;
  _Pips(this.f);
  static const m = {1: [4], 2: [0, 8], 3: [0, 4, 8], 4: [0, 2, 6, 8], 5: [0, 2, 4, 6, 8], 6: [0, 2, 3, 5, 6, 8]};
  @override
  void paint(Canvas c, Size s) {
    for (final i in m[f.clamp(1, 6)]!) {
      c.drawCircle(Offset(s.width * (.25 + .25 * (i % 3)), s.height * (.25 + .25 * (i ~/ 3))), s.width * .08, Paint()..color = const Color(0xFF222222));
    }
  }

  @override
  bool shouldRepaint(covariant _Pips o) => o.f != f;
}

class TimerRing extends StatefulWidget {
  final bool active;
  final num start, deadline;
  final int Function() now;
  final Widget child;
  const TimerRing({super.key, required this.active, required this.start, required this.deadline, required this.now, required this.child});
  @override
  State<TimerRing> createState() => _TRState();
}

class _TRState extends State<TimerRing> {
  Timer? t;
  @override
  void initState() {
    super.initState();
    t = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (widget.active && mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    var f = 0.0;
    if (widget.active) {
      final n = widget.now(), tot = (widget.deadline - widget.start).toDouble();
      f = n < widget.start ? 1 : tot <= 0 ? 0 : ((widget.deadline - n) / tot).clamp(0.0, 1.0).toDouble();
    }
    return CustomPaint(painter: _Ring(f, f > .5 ? kGreen : f > .25 ? Colors.orange : Colors.red), child: Padding(padding: const EdgeInsets.all(6), child: widget.child));
  }
}

class _Ring extends CustomPainter {
  final double f;
  final Color col;
  _Ring(this.f, this.col);
  @override
  void paint(Canvas c, Size s) {
    final r = Rect.fromLTWH(2, 2, s.width - 4, s.height - 4);
    c.drawArc(r, 0, math.pi * 2, false, Paint()..style = PaintingStyle.stroke..strokeWidth = 4..color = Colors.white12);
    if (f > 0) c.drawArc(r, -math.pi / 2, math.pi * 2 * f, false, Paint()..style = PaintingStyle.stroke..strokeWidth = 4..strokeCap = StrokeCap.round..color = col);
  }

  @override
  bool shouldRepaint(covariant _Ring o) => o.f != f || o.col != col;
}
