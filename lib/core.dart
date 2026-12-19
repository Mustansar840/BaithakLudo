// lib/core.dart - constants, colors, Ludo board geometry, helpers, sounds
// NOTE: Claude chat ke files mein kuch shared helpers (kColors, gridPos, mp,
// legalMoves, fns, toast, gradientBg, Sfx.vol) core.dart se expected thay
// lekin woh wale core version mein maujood nahi thay - woh yahan add kiye
// gaye hain taake board/voice/room_screen/main compile ho saken.
import 'dart:math';
import 'package:audioplayers/audioplayers.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Agora console se App ID yahan paste karo (agora.io -> Project -> App ID)
const String kAgoraAppId = 'YOUR_AGORA_APP_ID';

/// Firebase functions region (functions/index.js REGION se match kare)
const String kFunctionsRegion = 'europe-west1';
final FirebaseFunctions fns = FirebaseFunctions.instanceFor(region: kFunctionsRegion);

const List<String> kAvatars = ['😎', '🦁', '🐯', '🦊', '🐼', '👑', '🔥', '⚡', '🎯', '🚀', '💎', '🌟'];

const Color kGold = Color(0xFFFFC94D);
const Color kGreen = Color(0xFF30A46C);
const Color kBg1 = Color(0xFF1B1735);
const Color kBg2 = Color(0xFF0D0B1E);
const Color kMuted = Color(0xFF9B94C7);
const List<Color> kColors = [
  Color(0xFFE5484D), // red (left)
  Color(0xFF30A46C), // green (top)
  Color(0xFFF5D90A), // yellow (right)
  Color(0xFF3E7BFA), // blue (bottom)
];

class C {
  static const bg = kBg2;
  static const card = kBg1;
  static const card2 = Color(0xFF241E45);
  static const gold = kGold;
  static const text = Color(0xFFF3F0FF);
  static const dim = kMuted;
  static const seats = kColors;
  static const List<String> seatNames = ['Red', 'Green', 'Yellow', 'Blue'];
}

Widget gradientBg({Widget? child}) => Container(
      decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [kBg1, kBg2])),
      child: child,
    );

void toast(BuildContext context, String msg) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).hideCurrentSnackBar();
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 2)));
}

// ---------------- Ludo board geometry (x = column, y = row) ----------------
const List<int> kOff = [0, 13, 26, 39];
const List<int> kStartOffset = kOff;
const Set<int> kSafe = {0, 8, 13, 21, 26, 34, 39, 47};

/// Yard (base) top-left origin per seat
const List<List<double>> kYard = [[0, 0], [9, 0], [9, 9], [0, 9]];

/// 52-cell main track [x, y], clockwise, Red start (1,6) se
const List<List<int>> kTrack = [
  [1, 6], [2, 6], [3, 6], [4, 6], [5, 6],
  [6, 5], [6, 4], [6, 3], [6, 2], [6, 1], [6, 0],
  [7, 0],
  [8, 0], [8, 1], [8, 2], [8, 3], [8, 4], [8, 5],
  [9, 6], [10, 6], [11, 6], [12, 6], [13, 6], [14, 6],
  [14, 7],
  [14, 8], [13, 8], [12, 8], [11, 8], [10, 8], [9, 8],
  [8, 9], [8, 10], [8, 11], [8, 12], [8, 13], [8, 14],
  [7, 14],
  [6, 14], [6, 13], [6, 12], [6, 11], [6, 10], [6, 9],
  [5, 8], [4, 8], [3, 8], [2, 8], [1, 8], [0, 8],
  [0, 7],
  [0, 6],
];

/// Home lane cells (relative steps 51..55) per seat
List<List<int>> lane(int color) => const [
      [[1, 7], [2, 7], [3, 7], [4, 7], [5, 7]],
      [[7, 1], [7, 2], [7, 3], [7, 4], [7, 5]],
      [[13, 7], [12, 7], [11, 7], [10, 7], [9, 7]],
      [[7, 13], [7, 12], [7, 11], [7, 10], [7, 9]],
    ][color];

/// Token position: -1 yard, 0..50 main track (relative), 51..55 home lane,
/// 56 finished. Returns center in grid units.
Offset gridPos(int color, int pos, int idx) {
  if (pos < 0) {
    final y = kYard[color];
    return Offset(y[0] + (idx % 2 == 0 ? 2 : 4), y[1] + (idx < 2 ? 2 : 4));
  }
  if (pos <= 50) {
    final t = kTrack[(kOff[color] + pos) % 52];
    return Offset(t[0] + .5, t[1] + .5);
  }
  if (pos <= 55) {
    final l = lane(color)[pos - 51];
    return Offset(l[0] + .5, l[1] + .5);
  }
  const centers = [Offset(6.8, 7.5), Offset(7.5, 6.8), Offset(8.2, 7.5), Offset(7.5, 8.2)];
  return centers[color] + Offset((idx % 2 - .5) * .35, (idx ~/ 2 - .5) * .35);
}

// ---------------- Data helpers (RTDB dynamic maps) ----------------
Map mp(dynamic v) => v is Map ? v : const {};
List<int> ints(dynamic v) => v is List ? v.map((e) => (e as num).toInt()).toList() : <int>[];
Map<String, List<int>> pawnsOf(dynamic v) {
  final out = <String, List<int>>{};
  if (v is Map) v.forEach((k, val) => out['$k'] = ints(val));
  return out;
}

/// Server (functions/index.js legal) jaisi legal moves
List<int> legalMoves(Map game, Map meta, String uid, int dice) {
  final fast = meta['mode'] == 'fast';
  final arr = ints(mp(game['pawns'])[uid]);
  final r = <int>[];
  for (var i = 0; i < arr.length; i++) {
    final p = arr[i];
    if (p == -1) {
      if (dice == 6 || fast) r.add(i);
    } else if (p < 56 && p + dice <= 56) {
      r.add(i);
    }
  }
  return r;
}

class Ludo {
  static int globalIndex(int seat, int rel) => (kOff[seat] + rel) % 52;
  static bool canMove(int pos, int dice) => pos == 56 ? false : pos == -1 ? dice == 6 : pos + dice <= 56;
  static bool allHome(List<int> tokens) => tokens.every((p) => p == 56);
}

// ---------------- Sounds ----------------
class Sfx {
  static final AudioPlayer _p = AudioPlayer();
  static bool muted = false;
  static double _vol = .8;
  static double get vol => muted ? 0 : _vol;
  static set vol(double v) {
    _vol = v.clamp(0, 1);
    muted = _vol == 0;
    SharedPreferences.getInstance().then((sp) {
      sp.setDouble('vol', _vol);
      sp.setBool('muted', muted);
    });
  }

  static Future<void> init() async {
    final sp = await SharedPreferences.getInstance();
    muted = sp.getBool('muted') ?? false;
    _vol = sp.getDouble('vol') ?? .8;
  }

  static Future<void> play(String name) async {
    if (muted || _vol == 0) return;
    try {
      await _p.stop();
      await _p.setVolume(_vol);
      await _p.play(AssetSource('sfx/$name.mp3'));
    } catch (_) {}
  }
}

String randomCode() {
  const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  final r = Random.secure();
  return List.generate(6, (_) => chars[r.nextInt(chars.length)]).join();
}

String cleanName(String n) {
  n = n.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (n.length > 14) n = n.substring(0, 14);
  return n.isEmpty ? 'Player' : n;
}
