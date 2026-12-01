// Uji migrasi di PostgreSQL lokal: alur fungsi API dan kesetaraan wasit SQL dengan referee.js.
// Tidak ikut npm test. Cara menjalankan ada di supabase/README.md.
import pg from 'pg'
import assert from 'node:assert/strict'
import { evaluateBattle } from '../../src/domain/referee.js'
import { NORMAL_RULES } from '../../src/config/gameRules.js'

const db = new pg.Client({ connectionString: process.env.DATABASE_URL ?? 'postgres://postgres:pg@127.0.0.1/fbtest' })
await db.connect()
const q = (sql, params) => db.query(sql, params).then((r) => r.rows)

async function as(uid, fn, args = []) {
  const placeholders = args.map((_, i) => `$${i + 1}`).join(', ')
  await db.query('begin')
  try {
    await db.query('set local role authenticated')
    await db.query("select set_config('request.jwt.claim.sub', $1, true)", [uid])
    const rows = await db.query(`select ${fn}(${placeholders}) as v`, args)
    await db.query('commit')
    return rows.rows[0].v
  } catch (error) {
    await db.query('rollback')
    throw error
  }
}
const expectHint = async (promise, hint) => {
  try { await promise } catch (e) { assert.equal(e.hint, hint, e.message); return e }
  assert.fail(`harus gagal dengan ${hint}`)
}
async function user(name) {
  const [row] = await q("insert into auth.users (email, raw_user_meta_data) values ($1, $2) returning id", [`${name}${Math.random()}@t.id`, { name }])
  return row.id
}

let passed = 0
const ok = (label) => { passed++; console.log('ok', label) }

// ---------- Alur ----------
const A = await user('Gusti'), B = await user('Naufal'), C = await user('Naqa')
assert.equal(await as(A, 'nama_pengguna', [B]), 'Naufal'); ok('profil dibuat trigger')

const id = await as(A, 'buat_room', [25, 'normal'])
assert.equal(id.length, 20)
await expectHint(as(A, 'buat_room', [30, 'normal']), 'invalid-argument'); ok('durasi 30 ditolak')
assert.equal(await as(B, 'buka_room', [id]), 'guest_lobby')
assert.equal(await as(B, 'buka_room', [id]), 'guest_lobby')
assert.equal(await as(A, 'buka_room', [id]), 'host_lobby')
assert.equal(await as(C, 'buka_room', [id]), 'full'); ok('tamu bergabung, orang ketiga penuh')
assert.equal(await as(C, 'buka_room', ['tidakada']), 'invalid')
const partial = await as(C, 'ambil_room', [id])
assert.deepEqual(Object.keys(partial).sort(), ['guestUid', 'meta']); ok('bukan peserta hanya meta dan guestUid')

await expectHint(as(B, 'atur_durasi', [id, 45]), 'permission-denied')
await as(A, 'atur_durasi', [id, 15])
await expectHint(as(A, 'minta_mulai', [id]), 'permission-denied')
await expectHint(as(A, 'simpan_notes', [id, '   ']), 'invalid-argument')
await expectHint(as(A, 'simpan_notes', [id, 'x'.repeat(141)]), 'invalid-argument')
await as(A, 'simpan_notes', [id, 'Traktir es teh.'])
await as(B, 'simpan_notes', [id, 'Bersihkan meja lab.'])
let roomB = await as(B, 'ambil_room', [id])
assert.deepEqual(roomB.notes, { [B]: 'Bersihkan meja lab.' }, 'Notes lawan tidak terbaca')
assert.deepEqual(roomB.notesSet, { [A]: true, [B]: true }); ok('Notes rahasia, notesSet terlihat')

await expectHint(as(B, 'konfirmasi_siap', [id]), 'permission-denied')
await expectHint(as(B, 'minta_mulai', [id]), 'permission-denied')
await as(A, 'minta_mulai', [id])
await as(B, 'konfirmasi_siap', [id])
await as(A, 'batal_mulai', [id])
roomB = await as(B, 'ambil_room', [id])
assert.equal(roomB.startRequested, false); assert.equal(roomB.ready, undefined); ok('Batal menghapus siap')
await as(A, 'minta_mulai', [id])
await as(A, 'konfirmasi_siap', [id])
await as(B, 'konfirmasi_siap', [id])
await as(A, 'mulai_battle', [id]) // idempoten
roomB = await as(B, 'ambil_room', [id])
assert.ok(roomB.battle.startedAt > 0)
const offsets = Object.values(roomB.battle.checkIns).map((c) => c.offsetMs)
assert.ok(offsets.length >= 1 && offsets.every((o) => o >= 240000 && o <= 15 * 60000 - 60000)); ok(`battle mulai, ${offsets.length} Check-In`)
await expectHint(as(A, 'simpan_notes', [id, 'ubah']), 'permission-denied'); ok('Notes terkunci saat battle')

// Geser jadwal supaya Check-In pertama terbuka sekarang
await q("update check_in set waktu_jadwal = now() - interval '2 seconds' where id_room = $1 and urutan = 1", [id])
await as(A, 'jawab_check_in', [id, 0])
await expectHint(as(A, 'jawab_check_in', [id, 0]), 'permission-denied')
await expectHint(as(C, 'jawab_check_in', [id, 0]), 'permission-denied'); ok('jawab Check-In sekali, bukan peserta ditolak')
await as(A, 'detak_kehadiran', [id, true])
await as(B, 'detak_kehadiran', [id, true])
await expectHint(as(A, 'klaim_hasil', [id]), 'permission-denied'); ok('klaim sebelum waktunya ditolak')

// Battle sudah berjalan 6 dari 15 menit saat B keluar
await q("update room set waktu_mulai = waktu_mulai - interval '6 minutes' where id_room = $1", [id])
await as(B, 'keluar_battle', [id])
await expectHint(as(B, 'keluar_battle', [id]), 'already-exists')
const roomA = await as(A, 'ambil_room', [id])
assert.deepEqual({ ...roomA.result, at: 0 }, { outcome: 'win', reason: 'forfeit', winnerUid: A, loserUid: B, at: 0 })
roomB = await as(B, 'ambil_room', [id])
assert.equal(roomB.notes[A], 'Traktir es teh.', 'yang kalah membaca Notes pemenang')
assert.equal(roomA.notes[B], undefined, 'pemenang tidak membaca Notes yang kalah'); ok('keluar = kalah, Notes pemenang terbuka')
const pa = await as(A, 'poin_room', [id]), pb = await as(B, 'poin_room', [id])
assert.equal(pa.delta, Math.floor((30 * 6) / 15)); assert.equal(pa.outcome, 'win'); assert.equal(pa.opponentName, 'Naufal')
assert.equal(pb.delta, Math.floor((5 * 6) / 15)); assert.equal(pb.outcome, 'loss')
assert.equal(Object.keys(await as(A, 'riwayat_saya')).length, 1); ok('poin sebanding menit berjalan, riwayat dari server')

// Keluar sebelum Check-In pertama dibuka: tanpa poin
const awal = await as(A, 'buat_room', [15, 'normal'])
await as(C, 'buka_room', [awal])
await as(A, 'simpan_notes', [awal, 'Traktir es teh.'])
await as(C, 'simpan_notes', [awal, 'Bayar parkir.'])
await as(A, 'minta_mulai', [awal])
await as(A, 'konfirmasi_siap', [awal])
await as(C, 'konfirmasi_siap', [awal])
await as(C, 'keluar_battle', [awal])
assert.equal((await as(A, 'poin_room', [awal])).delta, 0)
assert.equal((await as(C, 'poin_room', [awal])).delta, 0); ok('keluar sebelum Check-In pertama tidak berpoin')

// Demo tanpa poin
const demo = await as(A, 'buat_room', [null, 'demo'])
const demoRoom = await as(A, 'ambil_room', [demo])
assert.equal(demoRoom.meta.durationMin, 3); assert.equal(demoRoom.meta.mode, 'demo'); ok('room demo 3 menit')

// Sesi mandiri: waktu mulai dari server, 1 poin per 5 menit fokus bila Check-In aktif
const MIN = 60000
const mundurkan = (uid, menit) =>
  q(`update sesi_mandiri_berjalan set waktu_mulai = date_trunc('milliseconds', now()) - make_interval(mins => $2) where uid = $1`, [uid, menit])
const s1 = await as(A, 'mulai_sesi_mandiri', ['pomodoro', true])
await mundurkan(A, 30)
let now = Number(await as(A, 'waktu_server'))
await expectHint(as(A, 'simpan_sesi_mandiri', [s1.id, 31, now, false, 'manual']), 'invalid-argument') // melebihi waktu sejak mulai
await expectHint(as(A, 'simpan_sesi_mandiri', [s1.id, 20, now + 60 * MIN, false, 'manual']), 'invalid-argument') // selesai di masa depan
await expectHint(as(A, 'simpan_sesi_mandiri', [s1.id, 20, now, true, 'manual']), 'invalid-argument') // alasan tidak cocok
assert.equal(await as(A, 'simpan_sesi_mandiri', [s1.id, 27, now, false, 'keluar_tab']), s1.id)
assert.equal(await as(A, 'simpan_sesi_mandiri', [s1.id, 27, now, false, 'keluar_tab']), s1.id) // simpan ulang aman
await expectHint(as(B, 'simpan_sesi_mandiri', [s1.id, 1, now, false, 'manual']), 'invalid-argument') // sesi orang lain

const lama = await as(A, 'mulai_sesi_mandiri', ['block', true])
const s2 = await as(A, 'mulai_sesi_mandiri', ['block', false])
await mundurkan(A, 20)
now = Number(await as(A, 'waktu_server'))
await expectHint(as(A, 'simpan_sesi_mandiri', [lama.id, 20, now, true, 'selesai']), 'invalid-argument') // diganti sesi baru
await expectHint(as(A, 'simpan_sesi_mandiri', [s2.id, 20, now, false, 'lewat_checkin']), 'invalid-argument') // Check-In mati
await as(A, 'simpan_sesi_mandiri', [s2.id, 20, now, true, 'selesai'])
await expectHint(as(A, 'mulai_sesi_mandiri', ['lain', true]), 'invalid-argument')

const sesi = Object.values(await as(A, 'daftar_sesi_mandiri'))
assert.equal(sesi.length, 2)
assert.deepEqual(sesi.map((item) => item.points).sort(), [0, 5]) // 27 menit = 5 poin, tanpa Check-In = 0
assert.equal(sesi.find((item) => item.checkIn).technique, 'pomodoro')
assert.deepEqual(sesi.map((item) => item.endReason).sort(), ['completed', 'left_tab'])
assert.deepEqual(await as(B, 'daftar_sesi_mandiri'), {}); ok('sesi mandiri: mulai dari server, tidak paralel, poin dari server')

// Akses langsung ke tabel ditolak
await db.query('begin'); await db.query('set local role authenticated')
await db.query("select set_config('request.jwt.claim.sub', $1, true)", [B])
const visible = (await db.query('select id_room from room')).rows.map((r) => r.id_room)
let denied = false
try { await db.query('select * from notes_peserta') } catch { denied = true }
await db.query('rollback')
assert.deepEqual(visible.sort(), [id].sort()); assert.ok(denied); ok('RLS: room hanya milik peserta')
try { await as(A, 'privat.tulis_hasil', [id, {}]) ; assert.fail() } catch (e) { assert.match(e.message, /permission denied/) }
ok('fungsi privat tertutup')

// Waktu habis lewat klaim_hasil: seri, poin seri untuk keduanya
const tu = await as(A, 'buat_room', [15, 'normal'])
await q('insert into peserta_room (id_room, uid) values ($1, $2)', [tu, B])
await q("update room set status = 'berjalan', waktu_mulai = now() - interval '16 minutes' where id_room = $1", [tu])
await q("insert into check_in (id_room, urutan, waktu_jadwal) values ($1, 1, now() - interval '12 minutes')", [tu])
await q("insert into respons_check_in select $1::varchar, 1, uid, now() - interval '12 minutes' + interval '5 seconds' from peserta_room where id_room = $1::varchar", [tu])
await as(B, 'klaim_hasil', [tu])
const tuRoom = await as(A, 'ambil_room', [tu])
assert.equal(tuRoom.result.reason, 'timeup'); assert.equal(tuRoom.result.outcome, 'draw')
assert.equal((await as(B, 'poin_room', [tu])).delta, 15)
assert.equal((await as(A, 'poin_room', [tu])).focusMin, 15); ok('waktu habis = seri, menit fokus dibatasi durasi')

// ---------- Kesetaraan wasit SQL dan referee.js ----------
// Room acak ditulis langsung (superuser), lalu keputusan SQL dibandingkan dengan evaluateBattle
const STALE = NORMAL_RULES.presence.staleMs
function effective(room, nowMs) {
  const presence = {}
  for (const [uid, p] of Object.entries(room.presence ?? {})) {
    presence[uid] = p.online && nowMs - p.lastSeen > STALE ? { online: false, lastSeen: p.lastSeen } : p
  }
  return { ...room, presence }
}
const rnd = (n) => Math.floor(Math.random() * n)
let compared = 0, decided = 0
for (let k = 0; k < 600; k++) {
  const rid = await as(A, 'buat_room', [15, 'normal'])
  await q('insert into peserta_room (id_room, uid) values ($1, $2)', [rid, B])
  const start = Date.now() - 20 * 60000
  await q("update room set status = 'berjalan', waktu_mulai = to_timestamp($2 / 1000.0) where id_room = $1", [rid, start])
  const n = 1 + rnd(3)
  const offs = [240000 + rnd(5) * 1000, 480000 + rnd(5) * 1000, 720000 + rnd(5) * 1000].slice(0, n)
  for (let i = 0; i < n; i++) await q('insert into check_in values ($1, $2, to_timestamp($3 / 1000.0))', [rid, i + 1, start + offs[i]])
  for (const uid of [A, B]) {
    for (let i = 0; i < n; i++) {
      if (rnd(4) === 0) continue
      const at = start + offs[i] + rnd(25) * 1000 // kadang di luar jendela 20 detik
      await q('insert into respons_check_in values ($1, $2, $3, to_timestamp($4 / 1000.0))', [rid, i + 1, uid, at])
    }
    if (rnd(2)) {
      const last = start + rnd(16 * 60) * 1000
      await q('insert into kehadiran values ($1, $2, $3, to_timestamp($4 / 1000.0))', [rid, uid, rnd(3) > 0 ? false : true, last])
    }
  }
  const [{ v: raw }] = await q('select privat.bentuk_room($1, $2) as v', [rid, A])
  for (let t = 0; t < 4; t++) {
    const nowMs = start + rnd(17 * 60) * 1000
    const [{ v: sql }] = await q('select privat.nilai_battle($1, $2) as v', [rid, nowMs])
    const rawRunning = { ...raw }; delete rawRunning.result
    const js = evaluateBattle(effective(rawRunning, nowMs), nowMs)
    // ambil_room di atas mungkin sudah menulis hasil; nilai_battle hanya menilai room berjalan
    if (raw.result) break
    assert.deepEqual(sql, js, `room ${rid} now ${nowMs}`)
    compared++; if (js) decided++
  }
}
ok(`wasit SQL = referee.js pada ${compared} titik waktu (${decided} sudah ada hasil)`)

await db.end()
console.log(`\n${passed} lolos`)
