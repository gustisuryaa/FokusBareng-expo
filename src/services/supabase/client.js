// Klien Supabase, dibuat saat pertama dipakai supaya mode mock tidak pernah menyentuhnya.
import { createClient } from '@supabase/supabase-js'

const env = import.meta.env
let instance = null

export function supabase() {
  if (instance) return instance
  // Uji lokal dua pemain di satu peramban: sesi masuk disimpan per tab
  const perTab = env.VITE_SUPABASE_SESSION_PER_TAB === 'true' && typeof window !== 'undefined'
  instance = createClient(env.VITE_SUPABASE_URL, env.VITE_SUPABASE_PUBLISHABLE_KEY, {
    auth: perTab ? { storage: window.sessionStorage, storageKey: 'fokusbareng-sesi-tab' } : {},
  })
  return instance
}
