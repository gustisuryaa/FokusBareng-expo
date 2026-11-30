import { reactive } from 'vue'

// Sesi Belajar Mandiri yang sedang berjalan. Disimpan di localStorage supaya refresh atau tab yang
// tertutup tidak menghapus menit fokus yang sudah dijalani. Baru masuk database saat sesi berakhir.
const KEY = 'fokusbareng:solo-session'
// Rangkuman sesi terakhir: { summary, status: 'saving' | 'saved' | 'failed' }. Disimpan supaya
// refresh di Rangkuman tidak kehilangan menit fokus yang belum tersimpan.
const RESULT_KEY = 'fokusbareng:solo-result'
const hasBrowser = typeof window !== 'undefined' && typeof localStorage !== 'undefined'

// Penanda tab ini. Sesi hanya dijalankan oleh satu tab: tab yang terakhir membukanya (session.tabId).
export const TAB_ID = Math.random().toString(36).slice(2, 10)

function read(key = KEY) {
  if (!hasBrowser) return null
  try {
    return JSON.parse(localStorage.getItem(key))
  } catch {
    return null
  }
}

function write(key, value) {
  if (!hasBrowser) return
  if (value) localStorage.setItem(key, JSON.stringify(value))
  else localStorage.removeItem(key)
}

export const soloStore = reactive({
  session: read(),
  result: read(RESULT_KEY),
})

export function setSoloSession(session) {
  soloStore.session = session
  write(KEY, session)
}

export function setSoloResult(result) {
  soloStore.result = result
  write(RESULT_KEY, result)
}

// Perubahan dari tab lain ikut masuk ke store
if (hasBrowser) {
  window.addEventListener('storage', (event) => {
    if (event.key === KEY) soloStore.session = read()
  })
}
