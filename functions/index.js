// functions/index.js - Baithak Ludo server (2nd gen, europe-west1)
const { onCall, HttpsError } = require('firebase-functions/v2/https');
const { onSchedule } = require('firebase-functions/v2/scheduler');
const { setGlobalOptions } = require('firebase-functions/v2');
const admin = require('firebase-admin');
const { RtcTokenBuilder, RtcRole } = require('agora-token');
admin.initializeApp();
const db = admin.database();
const fs = admin.firestore();
const REGION = 'europe-west1';
setGlobalOptions({ region: REGION, maxInstances: 10 });
const APP_ID = process.env.AGORA_APP_ID;
const CERT = process.env.AGORA_APP_CERTIFICATE;
const COLORS = [0, 1, 2, 3], OFF = [0, 13, 26, 39], SAFE = new Set([0, 8, 13, 21, 26, 34, 39, 47]);
const TURN_MS = 30000;
const OPTS = { cors: true };
const bad = (m) => { throw new HttpsError('failed-precondition', m); };
const uidOf = (req) => { if (!req.auth) throw new HttpsError('unauthenticated', 'Login zaroori hai'); return req.auth.uid; };
const ridOf = (req) => { const r = String(req.data?.roomId || '').toUpperCase(); if (!/^[A-Z0-9]{6}$/.test(r)) bad('Room code ghalat hai'); return r; };
const ref = (rid) => db.ref('rooms/' + rid);
const now = () => Date.now();
const pad = (n) => String(n).padStart(6, '0');
function agoraUid(uid) { let h = 7; for (const c of uid) h = (h * 31 + c.charCodeAt(0)) >>> 0; return h % 2147483646 + 1; }
function cleanName(n) { n = String(n || 'Player').trim().replace(/\s+/g, ' ').slice(0, 14); return n || 'Player'; }
const clampAvatar = (a) => Math.max(0, Math.min(11, parseInt(a) || 0));
function code() { const c = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; let s = ''; for (let i = 0; i < 6; i++) s += c[Math.floor(Math.random() * c.length)]; return s; }
const seats0 = () => Object.fromEntries([0, 1, 2, 3, 4, 5, 6, 7].map(i => ['s' + i, { uid: '', locked: false, selfMuted: false }]));
async function load(rid) { const s = await ref(rid).once('value'); if (!s.exists()) bad('Room nahi mila'); return s.val(); }
function player(room, uid) { const p = room.players?.[uid]; if (!p) bad('Tum is room mein nahi ho'); return p; }
function freeColor(room) { const used = new Set(Object.values(room.players || {}).map(p => p.color)); return COLORS.find(c => !used.has(c)) ?? -1; }
function hostSeat(room) { for (let i = 0; i < 8; i++) if (room.seats?.['s' + i]?.uid === room.meta.hostUid) return i; return -1; }
async function touch(rid) { await ref(rid).child('meta/lastActive').set(now()); }

exports.createRoom = onCall(OPTS, async (req) => {
  const uid = uidOf(req), name = cleanName(req.data?.name), avatar = clampAvatar(req.data?.avatar);
  let rid = code();
  for (let i = 0; i < 5; i++) { if (!(await ref(rid).once('value')).exists()) break; rid = code(); }
  const seats = seats0(); seats.s0 = { uid, locked: false, selfMuted: false };
  await ref(rid).set({
    meta: { hostUid: uid, status: 'lobby', mode: 'classic', createdAt: now(), lastActive: now() },
    players: { [uid]: { name, avatar, color: 0, agoraUid: agoraUid(uid), hostMuted: false } },
    seats, presence: { [uid]: { online: true, ts: now() } },
  });
  return { roomId: rid };
});

exports.joinRoom = onCall(OPTS, async (req) => {
  const uid = uidOf(req), rid = ridOf(req);
  const room = await load(rid);
  if (room.players?.[uid]) { await touch(rid); return { roomId: rid }; }
  if (room.meta.status === 'playing') bad('Game chal raha hai, naya join nahi ho sakta');
  if (Object.keys(room.players || {}).length >= 12) bad('Room full hai');
  const color = freeColor(room);
  await ref(rid).update({
    ['players/' + uid]: { name: cleanName(req.data?.name), avatar: clampAvatar(req.data?.avatar), color, agoraUid: agoraUid(uid), hostMuted: false },
    ['presence/' + uid]: { online: true, ts: now() }, 'meta/lastActive': now(),
  });
  return { roomId: rid };
});

exports.leaveRoom = onCall(OPTS, async (req) => {
  const uid = uidOf(req), rid = ridOf(req);
  const room = await load(rid).catch(() => null);
  if (!room) return { ok: true };
  const upd = { ['presence/' + uid + '/online']: false, 'meta/lastActive': now() };
  for (let i = 0; i < 8; i++) if (room.seats?.['s' + i]?.uid === uid) upd['seats/s' + i] = { uid: '', locked: room.seats['s' + i].locked === true, selfMuted: false };
  if (room.meta.status !== 'playing') { upd['players/' + uid] = null; }
  if (room.meta.hostUid === uid) {
    const others = Object.keys(room.players || {}).filter(x => x !== uid && !room.players[x].bot);
    if (others.length) upd['meta/hostUid'] = others[0];
  }
  await ref(rid).update(upd);
  return { ok: true };
});

exports.addBot = onCall(OPTS, async (req) => {
  const uid = uidOf(req), rid = ridOf(req), room = await load(rid);
  if (room.meta.hostUid !== uid) bad('Sirf host bot add kar sakta hai');
  if (room.meta.status === 'playing') bad('Game chal raha hai');
  const color = freeColor(room);
  if (color < 0) bad('4 players poore hain');
  const botId = 'bot' + color;
  await ref(rid).update({ ['players/' + botId]: { name: 'Bot ' + (color + 1), avatar: color, color, agoraUid: 0, hostMuted: true, bot: true }, ['presence/' + botId]: { online: true, ts: now() }, 'meta/lastActive': now() });
  return { ok: true };
});

function orderOf(room) { return Object.entries(room.players || {}).filter(([, p]) => p.color >= 0).sort((a, b) => a[1].color - b[1].color).map(([id]) => id); }
function legal(room, uid, dice) {
  const fast = room.meta.mode === 'fast', arr = room.game.pawns[uid] || [], r = [];
  arr.forEach((p, i) => { if (p === -1) { if (dice === 6 || fast) r.push(i); } else if (p < 56 && p + dice <= 56) r.push(i); });
  return r;
}
function ev(room, e) { room.game.seq = (room.game.seq || 0) + 1; room.events = room.events || {}; room.events[pad(room.game.seq)] = e; }
function nextTurn(room, extra) {
  const g = room.game, order = g.order;
  if (!extra) { let i = order.indexOf(g.turn); for (let k = 0; k < order.length; k++) { i = (i + 1) % order.length; if ((g.pawns[order[i]] || []).some(p => p < 56)) break; } g.turn = order[i]; g.sixes = 0; }
  g.phase = 'ROLL'; g.dice = 0; g.turnStart = now(); g.deadline = now() + TURN_MS;
}
async function save(rid, room) { room.meta.lastActive = now(); await ref(rid).update({ meta: room.meta, players: room.players, seats: room.seats, game: room.game || null, events: room.events || null }); }

exports.startGame = onCall(OPTS, async (req) => {
  const uid = uidOf(req), rid = ridOf(req), room = await load(rid);
  if (room.meta.hostUid !== uid) bad('Sirf host start kar sakta hai');
  const order = orderOf(room);
  if (order.length < 2) bad('Kam se kam 2 players chahiye (bot add karo)');
  room.meta.mode = req.data?.mode === 'fast' ? 'fast' : 'classic';
  room.meta.status = 'playing';
  const n = room.meta.mode === 'fast' ? 2 : 4;
  room.game = { order, pawns: Object.fromEntries(order.map(id => [id, Array(n).fill(-1)])), turn: order[0], phase: 'ROLL', dice: 0, sixes: 0, seq: 0, winner: '', turnStart: now(), deadline: now() + TURN_MS };
  room.events = null;
  await save(rid, room);
  return { ok: true };
});

function doRoll(room, uid) {
  const g = room.game, dice = 1 + Math.floor(Math.random() * 6);
  g.dice = dice; g.sixes = dice === 6 ? (g.sixes || 0) + 1 : 0;
  const triple = g.sixes >= 3, moves = triple ? [] : legal(room, uid, dice);
  ev(room, { type: 'dice', uid, dice, noMove: moves.length === 0, triple });
  if (moves.length === 0) nextTurn(room, false);
  else { g.phase = 'MOVE'; g.turnStart = now(); g.deadline = now() + TURN_MS; }
  return dice;
}
function doMove(room, uid, pawn) {
  const g = room.game, dice = g.dice, arr = g.pawns[uid], from = arr[pawn];
  const to = from === -1 ? 0 : from + dice;
  const path = [];
  if (from === -1) path.push(0); else for (let p = from + 1; p <= to; p++) path.push(p);
  arr[pawn] = to;
  const kills = [];
  if (to >= 0 && to <= 50) {
    const gp = (OFF[room.players[uid].color] + to) % 52;
    if (!SAFE.has(gp)) for (const [id, p] of Object.entries(room.players)) {
      if (id === uid || p.color < 0 || !g.pawns[id]) continue;
      g.pawns[id].forEach((q, qi) => { if (q >= 0 && q <= 50 && (OFF[p.color] + q) % 52 === gp) { g.pawns[id][qi] = -1; kills.push(id); } });
    }
  }
  const home = to === 56, win = arr.every(p => p === 56);
  ev(room, { type: 'move', uid, pawn, from, path, kills, home, win, pawnsAfter: JSON.parse(JSON.stringify(g.pawns)) });
  if (win) { g.phase = 'END'; g.winner = uid; room.meta.status = 'ended'; recordStats(room, uid); }
  else nextTurn(room, dice === 6 || kills.length > 0 || home);
}
async function recordStats(room, winner) {
  try {
    const batch = fs.batch();
    for (const id of room.game.order) {
      if (room.players[id]?.bot) continue;
      batch.set(fs.doc('users/' + id), { played: admin.firestore.FieldValue.increment(1), wins: admin.firestore.FieldValue.increment(id === winner ? 1 : 0) }, { merge: true });
    }
    await batch.commit();
  } catch (e) { console.error('stats', e); }
}
function gameOf(room, uid) { if (room.meta.status !== 'playing' || !room.game) bad('Game nahi chal raha'); player(room, uid); return room.game; }

exports.rollDice = onCall(OPTS, async (req) => {
  const uid = uidOf(req), rid = ridOf(req), room = await load(rid), g = gameOf(room, uid);
  if (g.turn !== uid || g.phase !== 'ROLL') bad('Tumhari baari nahi');
  const dice = doRoll(room, uid);
  await save(rid, room);
  return { dice };
});
exports.movePawn = onCall(OPTS, async (req) => {
  const uid = uidOf(req), rid = ridOf(req), room = await load(rid), g = gameOf(room, uid);
  if (g.turn !== uid || g.phase !== 'MOVE') bad('Tumhari baari nahi');
  const pawn = parseInt(req.data?.pawn);
  if (!legal(room, uid, g.dice).includes(pawn)) bad('Ye goti nahi chal sakti');
  doMove(room, uid, pawn);
  await save(rid, room);
  return { ok: true };
});
exports.tick = onCall(OPTS, async (req) => {
  const uid = uidOf(req), rid = ridOf(req), room = await load(rid);
  player(room, uid);
  const g = room.game;
  if (!g || room.meta.status !== 'playing' || g.phase === 'END') return { ok: true };
  const turn = g.turn, p = room.players[turn];
  const pres = room.presence?.[turn];
  const offline = pres?.online === false && now() > g.turnStart + 1500;
  const bot = p?.bot === true && now() > g.turnStart + 1200;
  const timedOut = now() > g.deadline + 300;
  if (!offline && !bot && !timedOut) return { ok: true };
  if (g.phase === 'ROLL') { if (bot || offline) doRoll(room, turn); else { ev(room, { type: 'dice', uid: turn, dice: 0, noMove: true, timeout: true }); nextTurn(room, false); } }
  if (g.phase === 'MOVE' && room.game.turn === turn) {
    const moves = legal(room, turn, g.dice);
    if (moves.length) doMove(room, turn, moves[Math.floor(Math.random() * moves.length)]);
    else nextTurn(room, false);
  }
  await save(rid, room);
  return { ok: true };
});

exports.seat = onCall(OPTS, async (req) => {
  const uid = uidOf(req), rid = ridOf(req), room = await load(rid);
  player(room, uid);
  const a = req.data?.action, idx = parseInt(req.data?.idx), target = String(req.data?.target || '');
  const isHost = room.meta.hostUid === uid;
  const seatOf = (u) => { for (let i = 0; i < 8; i++) if (room.seats['s' + i]?.uid === u) return i; return -1; };
  const needHost = () => { if (!isHost) bad('Sirf host kar sakta hai'); };
  const validIdx = () => { if (!(idx >= 0 && idx < 8)) bad('Seat ghalat hai'); };
  if (a === 'take') { validIdx(); const s = room.seats['s' + idx]; if (s.locked) bad('Seat locked hai'); if (s.uid && s.uid !== uid) bad('Seat bhari hai'); const old = seatOf(uid); if (old >= 0 && old !== idx) room.seats['s' + old] = { uid: '', locked: room.seats['s' + old].locked === true, selfMuted: false }; room.seats['s' + idx] = { uid, locked: false, selfMuted: false }; }
  else if (a === 'leave') { const i = seatOf(uid); if (i >= 0) room.seats['s' + i] = { uid: '', locked: room.seats['s' + i].locked === true, selfMuted: false }; }
  else if (a === 'lock' || a === 'unlock') { needHost(); validIdx(); room.seats['s' + idx].locked = a === 'lock'; }
  else if (a === 'lockAll' || a === 'unlockAll') { needHost(); const hs = hostSeat(room); for (let i = 0; i < 8; i++) if (i !== hs) room.seats['s' + i].locked = a === 'lockAll'; }
  else if (a === 'muteAll' || a === 'unmuteAll') { needHost(); for (const [id, p] of Object.entries(room.players)) if (id !== uid) p.hostMuted = a === 'muteAll'; }
  else if (a === 'hostMute' || a === 'hostUnmute') { needHost(); if (room.players[target]) room.players[target].hostMuted = a === 'hostMute'; }
  else if (a === 'removeFromSeat') { needHost(); const i = seatOf(target); if (i >= 0) room.seats['s' + i] = { uid: '', locked: room.seats['s' + i].locked === true, selfMuted: false }; }
  else if (a === 'kick') { needHost(); if (target === uid) bad('Khud ko kick nahi kar sakte'); const i = seatOf(target); if (i >= 0) room.seats['s' + i] = { uid: '', locked: room.seats['s' + i].locked === true, selfMuted: false }; delete room.players[target]; if (room.presence) room.presence[target] = { online: false, ts: now() }; }
  else bad('Action ghalat hai');
  await save(rid, room);
  return { ok: true };
});

exports.getVoiceToken = onCall(OPTS, async (req) => {
  const uid = uidOf(req), rid = ridOf(req), room = await load(rid);
  player(room, uid);
  if (!APP_ID || !CERT) bad('Agora keys server par set nahi hain');
  const aUid = agoraUid(uid);
  const token = RtcTokenBuilder.buildTokenWithUid(APP_ID, CERT, rid, aUid, RtcRole.PUBLISHER, Math.floor(now() / 1000) + 3600, Math.floor(now() / 1000) + 3600);
  if (room.players[uid].agoraUid !== aUid) await ref(rid).child('players/' + uid + '/agoraUid').set(aUid);
  return { token, agoraUid: aUid };
});

exports.cleanupRooms = onSchedule({ schedule: 'every 60 minutes', region: REGION }, async () => {
  const s = await db.ref('rooms').once('value');
  const cutoff = now() - 6 * 3600 * 1000, upd = {};
  s.forEach((c) => { if ((c.val()?.meta?.lastActive || 0) < cutoff) upd[c.key] = null; });
  if (Object.keys(upd).length) await db.ref('rooms').update(upd);
});
