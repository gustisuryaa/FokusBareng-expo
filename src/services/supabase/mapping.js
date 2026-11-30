// Fungsi murni untuk services Supabase, dipisah supaya bisa dites tanpa jaringan.
import { END_REASON } from '../../domain/solo.js'
import { ERROR_CODES, ServiceError } from '../errors.js'

const KNOWN_CODES = new Set(Object.values(ERROR_CODES))

const AUTH_CODES = {
  user_already_exists: [ERROR_CODES.EMAIL_TAKEN, 'Email ini sudah terdaftar.'],
  email_exists: [ERROR_CODES.EMAIL_TAKEN, 'Email ini sudah terdaftar.'],
  invalid_credentials: [ERROR_CODES.INVALID_CREDENTIAL, 'Email atau kata sandi salah.'],
  weak_password: [ERROR_CODES.INVALID_ARGUMENT, 'Kata sandi terlalu pendek.'],
  email_address_invalid: [ERROR_CODES.INVALID_EMAIL, 'Email tidak valid.'],
}

// Galat jaringan dari fetch tidak punya kode Postgres maupun kode Auth
export function isNetworkError(error) {
  return Boolean(error) && !error.code && !error.hint && /fetch|network|load failed/i.test(String(error.message))
}

// Galat dari fungsi SQL membawa kode ERROR_CODES di HINT (lihat privat.gagal di migrasi)
export function toServiceError(error) {
  if (error instanceof ServiceError) return error
  if (error?.hint && KNOWN_CODES.has(error.hint)) return new ServiceError(error.hint, error.message)
  const auth = AUTH_CODES[error?.code]
  if (auth) return new ServiceError(auth[0], auth[1])
  if (isNetworkError(error)) return new ServiceError('unavailable', 'Koneksi bermasalah. Coba lagi.')
  return new ServiceError(error?.code || 'unknown', error?.message || 'Terjadi galat.')
}

// Alasan sesi mandiri berakhir: nilai klien ke nilai kolom sesi_mandiri.alasan_berakhir
export const END_REASON_SQL = Object.freeze({
  [END_REASON.COMPLETED]: 'selesai',
  [END_REASON.MANUAL]: 'manual',
  [END_REASON.MISSED_CHECKIN]: 'lewat_checkin',
  [END_REASON.LEFT_TAB]: 'keluar_tab',
})

// Presence disimpan sebagai detak. Pemain yang detaknya basi dianggap terputus sejak detak terakhir,
// sama seperti privat.kekalahan di server.
export function withEffectivePresence(room, serverNow, staleMs) {
  if (!room?.presence) return room
  let changed = false
  const presence = {}
  for (const [uid, entry] of Object.entries(room.presence)) {
    if (entry.online && serverNow - entry.lastSeen > staleMs) {
      presence[uid] = { online: false, lastSeen: entry.lastSeen }
      changed = true
    } else {
      presence[uid] = entry
    }
  }
  return changed ? { ...room, presence } : room
}

// Penanda singkat status presence, untuk memutuskan perlu emit ulang atau tidak
export function presenceKey(room) {
  return Object.entries(room?.presence ?? {})
    .map(([uid, entry]) => `${uid}:${entry.online}`)
    .sort()
    .join('|')
}
