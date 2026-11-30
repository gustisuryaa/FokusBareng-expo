// Fungsi SQL tidak bisa membaca gameRules.js, jadi angkanya ditulis ulang di migrasi (privat.aturan).
// Tes ini gagal bila salah satu diubah tanpa yang lain.
import { readFileSync, readdirSync } from 'node:fs'
import { describe, expect, it } from 'vitest'
import { DEMO_RULES, NORMAL_RULES, SOLO_RULES } from '../src/config/gameRules.js'

const folder = new URL('../supabase/migrations/', import.meta.url)
const sql = readdirSync(folder).map((name) => readFileSync(new URL(name, folder), 'utf8')).join('\n')

function block(mode) {
  const match = sql.match(new RegExp(`-- aturan-${mode}:mulai\\n'(.+)'\\n-- aturan-${mode}:selesai`))
  return JSON.parse(match[1])
}

function expected(rules) {
  return {
    durationsMin: rules.durationsMin,
    defaultDurationMin: rules.defaultDurationMin,
    roomTtlMs: rules.roomTtlMs,
    responseWindowMs: rules.checkIn.responseWindowMs,
    firstAtMs: rules.checkIn.firstAtMs,
    intervalMinMs: rules.checkIn.intervalMinMs,
    intervalMaxMs: rules.checkIn.intervalMaxMs,
    quietEndMs: rules.checkIn.quietEndMs,
    disconnectToleranceMs: rules.disconnectToleranceMs,
    staleMs: rules.presence.staleMs,
    notesMaxLength: rules.notes.maxLength,
    awardsPoints: rules.awardsPoints,
    points: rules.points,
  }
}

describe('angka solo di privat.aturan_solo sama dengan SOLO_RULES', () => {
  it('menit per poin dan batas menit fokus', () => {
    const match = sql.match(/-- aturan-solo:mulai\nselect '(.+)'::jsonb\n-- aturan-solo:selesai/)
    expect(JSON.parse(match[1])).toEqual({ minutesPerPoint: SOLO_RULES.minutesPerPoint, maxFocusMin: SOLO_RULES.maxFocusMin })
  })
  it('CHECK poin di tabel memakai menit per poin yang sama', () => {
    expect(sql).toContain(`menit_fokus / ${SOLO_RULES.minutesPerPoint} else 0`)
  })
})

describe('angka di privat.aturan sama dengan gameRules.js', () => {
  it('mode normal', () => expect(block('normal')).toEqual(expected(NORMAL_RULES)))
  it('mode demo', () => expect(block('demo')).toEqual(expected(DEMO_RULES)))
  it('CHECK durasi di tabel room', () => {
    expect(sql).toContain(`durasi_menit in (${NORMAL_RULES.durationsMin.join(', ')})`)
    expect(sql).toContain(`durasi_menit = ${DEMO_RULES.durationsMin[0]}`)
  })
})
