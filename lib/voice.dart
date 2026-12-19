// lib/voice.dart - Agora voice service + speaking avatar
import 'dart:async';
import 'dart:math' as math;
import 'package:agora_rtc_engine/agora_rtc_engine.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'core.dart';

class VoiceService {
  RtcEngine? _e;
  final speaking = ValueNotifier<Set<int>>({});
  final status = ValueNotifier<String>('🎙 connecting…');
  final _last = <int, int>{}, _remote = <int>{};
  Map<int, bool> _allowed = {};
  bool _talk = false, _joined = false;
  int myUid = 0;
  Timer? _t;
  void _log(String m) => debugPrint('AGORA $m');
  void _stat() {
    if (_joined) status.value = '🎙 live · ${_remote.length} online';
  }

  // Cloud Functions nahi hain: Agora App ID set ho to bina token join
  // (Agora project mein App Certificate band / testing mode rakho),
  // warna voice chup chaap band rahegi, error nahi ayega.
  String get _token => '';

  Future<void> join(String roomId, {int agoraUid = 0}) async {
    myUid = agoraUid;
    if (kAgoraAppId == 'YOUR_AGORA_APP_ID' || kAgoraAppId.isEmpty) {
      status.value = '🎙 voice setup baqi hai';
      return;
    }
    final st = await Permission.microphone.request();
    if (!st.isGranted) {
      status.value = '🎙 mic permission denied';
      if (st.isPermanentlyDenied) openAppSettings();
      return;
    }
    try {
      final token = _token;
      final e = _e = createAgoraRtcEngine();
      await e.initialize(RtcEngineContext(appId: kAgoraAppId, channelProfile: ChannelProfileType.channelProfileCommunication, audioScenario: AudioScenarioType.audioScenarioChatroom));
      e.registerEventHandler(RtcEngineEventHandler(
        onJoinChannelSuccess: (c, ms) async {
          _joined = true;
          _log('joined uid=${c.localUid}');
          _stat();
          await e.setEnableSpeakerphone(true);
          await setTalk(_talk);
        },
        onConnectionStateChanged: (c, s, r) {
          _log('state=$s reason=$r');
          if (s == ConnectionStateType.connectionStateFailed) status.value = '🎙 failed: $r';
        },
        onError: (err, m) {
          _log('ERR $err $m');
          status.value = '🎙 error $err';
        },
        onUserJoined: (c, uid, ms) {
          _log('remote joined $uid');
          _remote.add(uid);
          _one(uid);
          _stat();
        },
        onUserOffline: (c, uid, r) {
          _remote.remove(uid);
          _stat();
        },
        onTokenPrivilegeWillExpire: (c, t) async {},
        onAudioVolumeIndication: (c, sp, n, total) {
          final now = DateTime.now().millisecondsSinceEpoch;
          for (final s in sp) {
            if ((s.volume ?? 0) > 25) _last[(s.uid == null || s.uid == 0) ? myUid : s.uid!] = now;
          }
        },
      ));
      await e.enableAudio();
      await e.enableLocalAudio(false);
      await e.setAudioProfile(profile: AudioProfileType.audioProfileSpeechStandard, scenario: AudioScenarioType.audioScenarioChatroom);
      await e.setDefaultAudioRouteToSpeakerphone(true);
      await e.adjustRecordingSignalVolume(100);
      await e.adjustPlaybackSignalVolume(100);
      await e.enableAudioVolumeIndication(interval: 200, smooth: 3, reportVad: true);
      await e.joinChannel(token: token, channelId: roomId, uid: myUid, options: ChannelMediaOptions(channelProfile: ChannelProfileType.channelProfileCommunication, clientRoleType: ClientRoleType.clientRoleBroadcaster, publishMicrophoneTrack: true, autoSubscribeAudio: true));
      _t = Timer.periodic(const Duration(milliseconds: 200), (_) => _tick());
    } catch (err) {
      status.value = '🎙 $err';
      _log('join failed $err');
    }
  }

  Future<void> setTalk(bool on) async {
    _talk = on;
    final e = _e;
    if (e == null || !_joined) return;
    await e.enableLocalAudio(on);
    await e.muteLocalAudioStream(!on);
  }

  void applyAllowed(Map<int, bool> m) {
    _allowed = m;
    m.keys.forEach(_one);
  }

  void _one(int u) => _e?.muteRemoteAudioStream(uid: u, mute: !(_allowed[u] ?? false));
  void _tick() {
    final now = DateTime.now().millisecondsSinceEpoch;
    final s = <int>{};
    for (final en in _last.entries) {
      if (now - en.value > 400) continue;
      if (en.key == myUid ? _talk : _allowed[en.key] == true) s.add(en.key);
    }
    if (!setEquals(s, speaking.value)) speaking.value = s;
  }

  Future<void> dispose() async {
    _t?.cancel();
    final e = _e;
    _e = null;
    _joined = false;
    try {
      await e?.leaveChannel();
      await e?.release();
    } catch (_) {}
  }
}

class SpeakingAvatar extends StatefulWidget {
  final int uid;
  final ValueNotifier<Set<int>> speaking;
  final Widget child;
  final bool circle;
  const SpeakingAvatar({super.key, required this.uid, required this.speaking, required this.child, this.circle = true});
  @override
  State<SpeakingAvatar> createState() => _SAState();
}

class _SAState extends State<SpeakingAvatar> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Set<int>>(
        valueListenable: widget.speaking,
        builder: (_, s, __) {
          final on = s.contains(widget.uid);
          if (on && !c.isAnimating) c.repeat();
          if (!on && c.isAnimating) c.stop();
          return Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              decoration: BoxDecoration(shape: widget.circle ? BoxShape.circle : BoxShape.rectangle, borderRadius: widget.circle ? null : BorderRadius.circular(16), border: Border.all(color: on ? kGold : Colors.transparent, width: 3), boxShadow: on ? [BoxShadow(color: kGold.withAlpha(180), blurRadius: 14, spreadRadius: 2)] : []),
              child: widget.child,
            ),
            Positioned(
              top: -14,
              child: AnimatedOpacity(
                opacity: on ? 1 : 0,
                duration: const Duration(milliseconds: 150),
                child: AnimatedBuilder(
                  animation: c,
                  builder: (_, __) => Row(mainAxisSize: MainAxisSize.min, children: List.generate(5, (i) {
                    final h = 4 + 10 * math.sin(c.value * 2 * math.pi + i * 1.2).abs();
                    return Container(width: 3, height: h, margin: const EdgeInsets.symmetric(horizontal: 1.5), decoration: BoxDecoration(color: kGold, borderRadius: BorderRadius.circular(2)));
                  })),
                ),
              ),
            ),
          ]);
        },
      );
}
