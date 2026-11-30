import { reactive } from 'vue'

// Sesi Belajar Mandiri yang sedang berjalan. Disimpan di localStorage supaya refresh atau tab yang
// tertutup tidak menghapus menit fokus yang sudah dijalani. Baru masuk database saat sesi berakhir.
const KEY = 'fokusbareng:solo-session'
const hasBrowser = typeof window !== 'undefined' && typeof localStorage !== 'undefined'

// Penanda tab ini. Sesi hanya dijalankan oleh satu tab: tab yang terakhir membukanya (session.tabId).
export const TAB_ID = Math.random().toString(36).slice(2, 10)

function read() {
  if (!hasBrowser) return null
  try {
    return JSON.parse(localStorage.getItem(KEY))
  } catch {
    return null
  }
}

export const soloStore = reactive({
  session: read(),
})

export function setSoloSession(session) {
  soloStore.session = session
  if (!hasBrowser) return
  if (session) localStorage.setItem(KEY, JSON.stringify(session))
  else localStorage.removeItem(KEY)
}

// Perubahan dari tab lain ikut masuk ke store
if (hasBrowser) {
  window.addEventListener('storage', (event) => {
    if (event.key === KEY) soloStore.session = read()
  })
}
