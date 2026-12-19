// lib/core.dart - constants, colors, Ludo rules engine, sounds
import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Agora console se App ID yahan paste karo (agora.io -> Project -> App ID)
const String kAgoraAppId = 'YOUR_AGORA_APP_ID';

/// Firebase project region (functions deploy region se match kare)
const String kFunctionsRegion = 'asia-south1';

const List<String> kAvatars = ['😎', '🦁', '🐯', '🦊', '🐼', '👑', '🔥', '⚡', '🎯', '🚀', '💎', '🌟'];

class C {
  static const bg = Color(0xFF0D0B1E);
  static const card = Color(0xFF1B1735);
  static const card2 = Color(0xFF241E45);
  static const gold = Color(0xFFFFC94D);
  static const text = Color(0xFFF3F0FF);
  static const dim = Color(0xFF9B94C7);
  static const List<Color> seats = [
    Color(0xFFE5484D), // red
    Color(0xFF30A46C), // green
    Color(0xFFF5D90A), // yellow
    Color(0xFF3E7BFA), // blue
  ];
  static const List<String> seatNames = ['Red', 'Green', 'Yellow', 'Blue'];
}

// ---------------- Ludo board geometry ----------------
// Board 15x15. Har player ka track start offset:
const List<int> kStartOffset = [0, 13, 26, 39];
// Safe cells (global track index) - star + starting squares
const Set<int> kSafe = {0, 8, 13, 21, 26, 34, 39, 47};

/// 52-cell main track ke (row,col) coordinates, clockwise, Red start se.
const List<List<int>> kTrack = [
  [6, 1], [6, 2], [6, 3], [6, 4], [6, 5],
  [5, 6], [4, 6], [3, 6], [2, 6], [1, 6], [0, 6],
  [0, 7],
  [0, 8], [1, 8], [2, 8], [3, 8], [4, 8], [5, 8],
  [6, 9], [6, 10], [6, 11], [6, 12], [6, 13], [6, 14],
  [7, 14],
  [8, 14], [8, 13], [8, 12], [8, 11], [8, 10], [8, 9],
  [9, 8], [10, 8], [11, 8], [12, 8], [13, 8], [14, 8],
  [14, 7],
  [14, 6], [13, 6], [12, 6], [11, 6], [10, 6], [9, 6],
  [8, 5], [8, 4], [8, 3], [8, 2], [8, 1], [8, 0],
  [7, 0],
  [6, 0],
];

/// Home column (player-relative steps 51..55) coordinates per seat
const List<List<List<int>>> kHomeCol = [
  [[7, 1], [7, 2], [7, 3], [7, 4], [7, 5]],
  [[1, 7], [2, 7], [3, 7], [4, 7], [5, 7]],
  [[7, 13], [7, 12], [7, 11], [7, 10], [7, 9]],
  [[13, 7], [12, 7], [11, 7], [10, 7], [9, 7]],
];

/// Yard (base) token spots per seat
const List<List<List<double>>> kYard = [
  [[1.5, 1.5], [1.5, 3.5], [3.5, 1.5], [3.5, 3.5]],
  [[1.5, 10.5], [1.5, 12.5], [3.5, 10.5], [3.5, 12.5]],
  [[10.5, 10.5], [10.5, 12.5], [12.5, 10.5], [12.5, 12.5]],
  [[10.5, 1.5], [10.5, 3.5], [12.5, 1.5], [12.5, 3.5]],
];

/// Token position encoding: -1 = yard, 0..50 = main track (relative),
/// 51..55 = home column, 56 = finished (home triangle)
class Ludo {
  static int globalIndex(int seat, int rel) => (kStartOffset[seat] + rel) % 52;

  static bool canMove(int pos, int dice) {
    if (pos == 56) return false;
    if (pos == -1) return dice == 6;
    return pos + dice <= 56;
  }

  static int applyMove(int pos, int dice) => pos == -1 ? 0 : pos + dice;

  /// Kisi seat ke tokens jo is dice se chal sakte hain
  static List<int> movable(List<int> tokens, int dice) => [
        for (int i = 0; i < 4; i++)
          if (canMove(tokens[i], dice)) i
      ];

  /// Move ke baad capture check: returns list of [seat, tokenIndex] captured
  static List<List<int>> captures(int seat, int newRel, List<List<int>> all) {
    if (newRel < 0 || newRel > 50) return [];
    final g = globalIndex(seat, newRel);
    if (kSafe.contains(g)) return [];
    final out = <List<int>>[];
    for (int s = 0; s < all.length; s++) {
      if (s == seat) continue;
      for (int t = 0; t < 4; t++) {
        final p = all[s][t];
        if (p >= 0 && p <= 50 && globalIndex(s, p) == g) out.add([s, t]);
      }
    }
    return out;
  }

  static bool allHome(List<int> tokens) => tokens.every((p) => p == 56);
}

// ---------------- Sounds ----------------
class Sfx {
  static final AudioPlayer _p = AudioPlayer();
  static bool muted = false;
  static Future<void> init() async {
    final sp = await SharedPreferences.getInstance();
    muted = sp.getBool('muted') ?? false;
  }

  static Future<void> toggleMute() async {
    muted = !muted;
    final sp = await SharedPreferences.getInstance();
    await sp.setBool('muted', muted);
  }

  static Future<void> play(String name) async {
    if (muted) return;
    try {
      await _p.stop();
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
  if (n.length > 16) n = n.substring(0, 16);
  return n.isEmpty ? 'Player' : n;
}
