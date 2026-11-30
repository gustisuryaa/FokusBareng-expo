import { describe, expect, it } from 'vitest'
import { SOLO_RULES } from '../src/config/gameRules.js'
import {
  answerCheckIn,
  buildSegments,
  buildSoloEntry,
  calcSoloPoints,
  createSession,
  describeTechnique,
  formatDuration,
  getActiveCheckIn,
  getCheckInWindows,
  getMissedCheckIn,
  getPlanMs,
  getPosition,
  getTechnique,
  skipBreak,
  summarizeSolo,
} from '../src/domain/solo.js'

const MIN = 60_000
const START = 1_000_000

function getPlanFocusMin(technique) {
  const focusMin = technique.focusMin ?? Math.max(...SOLO_RULES.blockOptionsMin)
  return focusMin * technique.rounds
}

describe('rencana teknik', () => {
  it('Pomodoro: 4 fokus, 3 istirahat, total 1 jam 55 mnt (M11)', () => {
    const segments = buildSegments(getTechnique('pomodoro'))
    expect(segments.map((segment) => segment.kind)).toEqual(['focus', 'break', 'focus', 'break', 'focus', 'break', 'focus'])
    expect(formatDuration(getPlanMs(segments))).toBe('1 jam 55 mnt')
  })

  it('Satu blok memakai durasi pilihan tanpa istirahat', () => {
    const segments = buildSegments(getTechnique('block'), 45)
    expect(segments).toEqual([{ kind: 'focus', ms: 45 * MIN }])
    expect(formatDuration(getPlanMs(segments))).toBe('45 mnt')
  })

  it('deskripsi sama dengan teks Figma', () => {
    expect(describeTechnique(getTechnique('pomodoro'))).toBe('25 fokus · 5 istirahat · 4 putaran')
    expect(describeTechnique(getTechnique('long'))).toBe('50 fokus · 10 istirahat · 2 putaran')
    expect(describeTechnique(getTechnique('block'))).toBe('15, 25, 45, atau 60 menit tanpa istirahat')
  })
})

describe('posisi sesi', () => {
  const session = createSession({ techniqueId: 'pomodoro', checkIn: false, now: START })

  it('putaran 1 dari 4 dengan sisa waktu (M12)', () => {
    const position = getPosition(session, START + 6 * MIN + 40_000)
    expect(position).toMatchObject({ done: false, number: 1, count: 4, remainingMs: 18 * MIN + 20_000 })
    expect(position.segment.kind).toBe('focus')
  })

  it('istirahat 1 dari 3 setelah fokus pertama (M13)', () => {
    const position = getPosition(session, START + 25 * MIN + 48_000)
    expect(position).toMatchObject({ number: 1, count: 3, remainingMs: 4 * MIN + 12_000 })
    expect(position.segment.kind).toBe('break')
  })

  it('lewati istirahat: putaran 2 mulai saat itu dan sisa sesi berkurang', () => {
    const at = START + 26 * MIN
    const skipped = skipBreak(session, at)
    const position = getPosition(skipped, at)
    expect(position.segment.kind).toBe('focus')
    expect(position.number).toBe(2)
    expect(position.endAt).toBe(getPosition(session, at).endAt - 4 * MIN)
  })

  it('selesai setelah segmen terakhir', () => {
    expect(getPosition(session, START + 115 * MIN).done).toBe(true)
  })
})

describe('Check-In mandiri', () => {
  const fixed = () => 0
  const session = createSession({ techniqueId: 'block', blockMin: 25, checkIn: true, now: START, random: fixed })
  const [first] = getCheckInWindows(session)

  it('memakai jendela 20 detik seperti Arena', () => {
    expect(first.openAt).toBe(START + SOLO_RULES.checkIn.firstAtMs)
    expect(first.deadline - first.openAt).toBe(20_000)
    expect(getActiveCheckIn(session, first.openAt + 1)).toEqual(first)
  })

  it('terlewat: dicatat tidak selesai, menit fokus sampai Check-In dibuka', () => {
    const at = first.deadline + 1
    expect(getMissedCheckIn(session, at)).toEqual(first)
    expect(buildSoloEntry(session, first.openAt, false)).toMatchObject({ technique: 'block', focusMin: 4, completed: false })
  })

  it('dijawab: tidak aktif dan tidak terlewat', () => {
    const answered = answerCheckIn(session, first.key)
    expect(getActiveCheckIn(answered, first.openAt + 1)).toBeNull()
    expect(getMissedCheckIn(answered, first.deadline + 1)).toBeNull()
  })

  it('tanpa Check-In: tidak ada jadwal', () => {
    expect(getCheckInWindows(createSession({ techniqueId: 'pomodoro', checkIn: false, now: START }))).toEqual([])
  })
})

describe('poin', () => {
  it('1 poin per 5 menit fokus, dibulatkan ke bawah', () => {
    const points = (min) => calcSoloPoints(min, true)
    expect([4, 5, 9, 15, 25, 45, 60, 100].map(points)).toEqual([0, 1, 1, 3, 5, 9, 12, 20])
  })

  it('tanpa Check-In tidak ada poin', () => {
    expect(calcSoloPoints(100, false)).toBe(0)
  })

  it('selalu bilangan bulat untuk semua pilihan durasi', () => {
    for (const min of [...SOLO_RULES.blockOptionsMin, 100]) {
      expect(Number.isInteger(calcSoloPoints(min, true))).toBe(true)
    }
  })

  it('batas menit fokus satu sesi = rencana terpanjang', () => {
    const plans = SOLO_RULES.techniques.map((technique) =>
      getPlanFocusMin(technique),
    )
    expect(SOLO_RULES.maxFocusMin).toBe(Math.max(...plans))
    expect(SOLO_RULES.maxFocusMin).toBe(100)
  })

  it('entri sesi memuat status Check-In, bukan poin', () => {
    const session = createSession({ techniqueId: 'pomodoro', checkIn: true, now: START })
    const entry = buildSoloEntry(session, START + 40 * MIN, false)
    expect(entry.checkIn).toBe(true)
    expect(entry).not.toHaveProperty('points')
  })
})

describe('riwayat', () => {
  it('menit fokus tidak menghitung istirahat', () => {
    const session = createSession({ techniqueId: 'pomodoro', checkIn: false, now: START })
    expect(buildSoloEntry(session, START + 40 * MIN, false).focusMin).toBe(35)
    expect(buildSoloEntry(session, START + 115 * MIN, true).focusMin).toBe(100)
  })

  it('Hari ini, Minggu ini, dan Sesi selesai', () => {
    const now = new Date(2026, 10, 25, 20, 0).getTime() // Rabu
    const entries = {
      a: { technique: 'pomodoro', focusMin: 100, endedAt: new Date(2026, 10, 25, 9).getTime(), completed: true },
      b: { technique: 'block', focusMin: 10, endedAt: new Date(2026, 10, 24, 9).getTime(), completed: false },
      c: { technique: 'long', focusMin: 100, endedAt: new Date(2026, 10, 22, 9).getTime(), completed: true }, // Minggu lalu
    }
    const summary = summarizeSolo(entries, now)
    expect(summary).toMatchObject({ todayMin: 100, weekMin: 110, completedCount: 2 })
    expect(summary.recent.map((entry) => entry.id)).toEqual(['a', 'b', 'c'])
  })
})
