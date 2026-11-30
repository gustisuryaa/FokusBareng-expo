import { describe, expect, it } from 'vitest'
import { ERROR_CODES } from '../src/services/errors.js'
import { readFileSync, readdirSync } from 'node:fs'
import { END_REASON } from '../src/domain/solo.js'
import { END_REASON_SQL, presenceKey, toServiceError, withEffectivePresence } from '../src/services/supabase/mapping.js'

describe('toServiceError', () => {
  it('kode dari HINT fungsi SQL', () => {
    const error = toServiceError({ code: 'P0001', hint: 'permission-denied', message: 'Kamu bukan peserta room ini.' })
    expect(error).toMatchObject({ code: ERROR_CODES.PERMISSION_DENIED, message: 'Kamu bukan peserta room ini.' })
  })
  it('galat Auth', () => {
    expect(toServiceError({ code: 'user_already_exists' }).code).toBe(ERROR_CODES.EMAIL_TAKEN)
    expect(toServiceError({ code: 'invalid_credentials' }).code).toBe(ERROR_CODES.INVALID_CREDENTIAL)
    expect(toServiceError({ code: 'email_address_invalid' }).code).toBe(ERROR_CODES.INVALID_EMAIL)
  })
  it('galat jaringan', () => {
    expect(toServiceError({ message: 'TypeError: Failed to fetch' }).code).toBe('unavailable')
  })
})

describe('withEffectivePresence', () => {
  const room = { presence: { a: { online: true, lastSeen: 1000 }, b: { online: false, lastSeen: 500 } } }
  it('detak basi dianggap terputus sejak detak terakhir', () => {
    const result = withEffectivePresence(room, 8000, 6000)
    expect(result.presence.a).toEqual({ online: false, lastSeen: 1000 })
    expect(result.presence.b).toEqual({ online: false, lastSeen: 500 })
  })
  it('detak segar tidak diubah', () => {
    expect(withEffectivePresence(room, 6000, 6000)).toBe(room)
    expect(presenceKey(room)).toBe('a:true|b:false')
  })
})

describe('alasan sesi mandiri berakhir', () => {
  const folder = new URL('../supabase/migrations/', import.meta.url)
  const sql = readdirSync(folder).map((name) => readFileSync(new URL(name, folder), 'utf8')).join('\n')

  it('setiap alasan klien punya nilai SQL yang diterima CHECK tabel', () => {
    for (const reason of Object.values(END_REASON)) {
      expect(sql).toContain(`'${END_REASON_SQL[reason]}'`)
      expect(sql).toContain(`then '${reason}'`)
    }
  })
})
