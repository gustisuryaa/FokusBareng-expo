<script setup>
import BrandLogo from '@/components/ui/BrandLogo.vue'
// Figma: M12 dan D08 (fokus), M13 dan D08i (istirahat). Logika sesi: src/domain/solo.js.
// Sesi dicatat ke database saat selesai, diakhiri, Check-In terlewat, atau tab ditinggal terlalu lama.
import { computed, onBeforeUnmount, onMounted, ref, watch } from 'vue'
import { onBeforeRouteLeave, useRouter } from 'vue-router'
import CheckInDialog from '@/components/arena/CheckInDialog.vue'
import TimerRing from '@/components/arena/TimerRing.vue'
import LeftTabDialog from '@/components/solo/LeftTabDialog.vue'
import RhythmBar from '@/components/solo/RhythmBar.vue'
import AppButton from '@/components/ui/AppButton.vue'
import SheetDialog from '@/components/ui/SheetDialog.vue'
import { useServerClock } from '@/composables/useServerClock'
import { showToast } from '@/composables/useToast'
import {
  END_REASON,
  SEGMENT,
  answerCheckIn,
  buildSoloEntry,
  calcSoloPoints,
  formatDuration,
  getActiveCheckIn,
  getAwayFocusMs,
  getCheckInWindows,
  getPosition,
  getStopPoint,
  getTechnique,
  hideSession,
  showSession,
  skipBreak,
} from '@/domain/solo'
import { SOLO_RULES } from '@/config/gameRules'
import { saveSoloSession } from '@/services'
import { TAB_ID, setSoloSession, soloStore } from '@/stores/soloStore'

const router = useRouter()
const { now, read } = useServerClock()

// Salinan lokal tetap ada setelah sesi berakhir, supaya dialog "Waktu habis" masih bisa tampil
const session = ref(soloStore.session)
const ended = ref(false)
const missedWindow = ref(null)
// Hasil sesi yang dihentikan karena keluar tab, untuk dialog
const leftTab = ref(null)
const exitOpen = ref(false)
let pendingRoute = null
// Sesi diambil alih atau diakhiri tab lain: halaman ini keluar tanpa mengakhiri sesi
let handedOff = false
// Sesi dibuka lagi setelah tab ditutup atau dimuat ulang: aturan keluar tab berlaku walau tanpa Check-In
let resuming = Boolean(session.value?.hiddenAt)

const toleranceSec = SOLO_RULES.leaveTabToleranceMs / 1000

const technique = computed(() => (session.value ? getTechnique(session.value.techniqueId) : null))
const position = computed(() => (session.value ? getPosition(session.value, Math.max(now.value, session.value.startedAt)) : null))
const segment = computed(() => position.value?.segment ?? null)
const isBreak = computed(() => segment.value?.kind === SEGMENT.BREAK)
const hasBreaks = computed(() => session.value?.segments.some((item) => item.kind === SEGMENT.BREAK))

const statusText = computed(() => {
  if (!position.value || position.value.done) return ''
  const { number, count } = position.value
  return isBreak.value ? `Istirahat ${number} dari ${count}` : `Putaran ${number} dari ${count}`
})

const helperText = computed(() => {
  if (isBreak.value) return `Berdiri sebentar. Putaran ${position.value.number + 1} mulai otomatis.`
  return session.value?.checkIn
    ? `Check-In acak aktif. Keluar tab lebih dari ${toleranceSec} detik menghentikan sesi.`
    : 'Check-In acak mati. Sesi ini tidak berpoin.'
})

const rhythmItems = computed(() =>
  (position.value?.timeline ?? []).map((item) => ({
    kind: item.kind,
    ms: item.ms,
    state: item.index < segment.value.index ? 'done' : item.index === segment.value.index ? 'current' : 'future',
  })),
)
const marker = computed(() => {
  if (!position.value) return 0
  const { startedAt } = session.value
  return (Math.min(now.value, position.value.endAt) - startedAt) / (position.value.endAt - startedAt)
})

const active = computed(() => (session.value && !ended.value ? getActiveCheckIn(session.value, now.value) : null))
// Nomor Check-In sepanjang sesi, mulai dari 1
const checkInNumber = computed(() => {
  const key = missedWindow.value?.key ?? active.value?.key
  return session.value && key ? getCheckInWindows(session.value).findIndex((window) => window.key === key) + 1 : 1
})
const checkInSeconds = computed(() => (active.value ? Math.max(0, Math.ceil((active.value.deadline - now.value) / 1000)) : 0))

// Isi dialog "Akhiri sesi?": menit dan poin bila diakhiri sekarang
const exitEntry = computed(() => (session.value ? buildSoloEntry(session.value, now.value, END_REASON.MANUAL) : null))
const exitText = computed(() => {
  const focusMin = exitEntry.value?.focusMin ?? 0
  if (focusMin < 1) return 'Sesi di bawah 1 menit tidak dicatat.'
  const points = calcSoloPoints(focusMin, session.value.checkIn)
  return `${focusMin} menit fokus tetap tersimpan${points > 0 ? `, +${points} poin` : ''}.`
})

function handleAnswer() {
  if (!active.value) return
  update(answerCheckIn(session.value, active.value.key))
}

function update(next) {
  session.value = next
  setSoloSession(next)
}

function handleSkip() {
  update(skipBreak(session.value, read()))
}

// notify = false saat dialog sudah menjelaskan apa yang terjadi. Mengembalikan true bila tersimpan.
async function endSession(endedAt, endReason, { notify = true } = {}) {
  if (ended.value) return false
  ended.value = true
  const entry = buildSoloEntry(session.value, endedAt, endReason)
  setSoloSession(null)
  // Sesi di bawah satu menit tidak dicatat supaya riwayat tidak berisi sesi kosong
  if (entry.focusMin < 1) return false
  try {
    await saveSoloSession(entry)
    const points = calcSoloPoints(entry.focusMin, entry.checkIn)
    if (notify) showToast(points > 0 ? `Sesi tersimpan, +${points} poin` : 'Sesi tersimpan')
    return true
  } catch {
    showToast('Sesi gagal disimpan.')
    return false
  }
}

// Check-In terlewat atau keluar tab terlalu lama
async function stopSession(stop) {
  if (ended.value) return
  if (stop.reason === END_REASON.MISSED_CHECKIN) {
    missedWindow.value = stop.window
    await endSession(stop.at, stop.reason, { notify: false })
    return
  }
  const entry = buildSoloEntry(session.value, stop.at, stop.reason)
  leftTab.value = { focusMin: entry.focusMin, points: calcSoloPoints(entry.focusMin, entry.checkIn), saved: null }
  const saved = await endSession(stop.at, stop.reason, { notify: false })
  leftTab.value = { ...leftTab.value, saved }
}

function backToSolo() {
  router.replace({ name: 'solo' })
}

function handleEnd() {
  pendingRoute = null
  exitOpen.value = true
}

async function confirmEnd() {
  exitOpen.value = false
  await endSession(read(), END_REASON.MANUAL)
  router.replace(pendingRoute ?? { name: 'solo' })
}

watch(now, async (time) => {
  if (!session.value || ended.value) return
  const stop = getStopPoint(session.value, time, { strict: resuming })
  if (stop) {
    await stopSession(stop)
    return
  }
  if (resuming) {
    resuming = false
    update(showSession(session.value))
  }
  if (position.value?.done) {
    await endSession(position.value.endAt, END_REASON.COMPLETED)
    backToSolo()
  }
})

// Navigasi keluar selama sesi aktif minta konfirmasi dulu, seperti Arena
onBeforeRouteLeave((to) => {
  if (ended.value || handedOff || !session.value) return true
  pendingRoute = to.fullPath
  exitOpen.value = true
  return false
})

// Tab lain mengambil alih atau mengakhiri sesi ini (lewat event storage di soloStore)
watch(
  () => soloStore.session,
  (stored) => {
    if (ended.value || handedOff || !session.value) return
    if (stored && stored.tabId === TAB_ID) return
    handedOff = true
    if (stored) {
      showToast('Sesi dilanjutkan di tab lain.')
      router.replace({ name: 'dashboard' })
      return
    }
    showToast('Sesi sudah berakhir di tab lain.')
    backToSolo()
  },
)

// Keluar tab dan layar tetap menyala

function onHide() {
  if (!session.value || ended.value || handedOff) return
  update(hideSession(session.value, read()))
}

function onReturn() {
  if (!session.value?.hiddenAt || ended.value || handedOff) return
  const time = read()
  const stop = getStopPoint(session.value, time)
  if (stop) {
    stopSession(stop)
    return
  }
  const awaySec = Math.round(getAwayFocusMs(session.value, time) / 1000)
  update(showSession(session.value))
  if (awaySec < 1) return
  showToast(
    session.value.checkIn
      ? `Kamu keluar tab ${awaySec} detik. Lebih dari ${toleranceSec} detik saat fokus, sesi berhenti.`
      : 'Kamu keluar tab. Sesi tanpa Check-In tetap jalan dan tidak berpoin.',
  )
}

let wakeLock = null
async function requestWakeLock() {
  try {
    wakeLock = await navigator.wakeLock?.request('screen')
  } catch {
    // Ditolak peramban: sesi tetap jalan
  }
}
function onVisibility() {
  if (document.visibilityState === 'hidden') {
    onHide()
    return
  }
  onReturn()
  if (wakeLock?.released !== false) requestWakeLock()
}

// Peramban hanya menampilkan peringatan bawaan; teks kustom diabaikan
function onBeforeUnload(event) {
  if (!session.value || ended.value || handedOff) return
  event.preventDefault()
  event.returnValue = ''
}

onMounted(() => {
  if (!session.value) {
    router.replace({ name: 'solo' })
    return
  }
  // Tab yang terakhir membuka sesi menjadi pemiliknya; tab lama pindah ke Dasbor.
  // hiddenAt dari tab sebelumnya dinilai di detak pertama.
  update({ ...session.value, tabId: TAB_ID })
  requestWakeLock()
  document.addEventListener('visibilitychange', onVisibility)
  window.addEventListener('pagehide', onHide)
  window.addEventListener('beforeunload', onBeforeUnload)
})

onBeforeUnmount(() => {
  document.removeEventListener('visibilitychange', onVisibility)
  window.removeEventListener('pagehide', onHide)
  window.removeEventListener('beforeunload', onBeforeUnload)
  wakeLock?.release?.().catch(() => {})
})
</script>

<template>
  <div v-if="session && segment" class="session">
    <header class="session__app-header only-desktop">
      <BrandLogo class="heading-24" />
      <p class="caption-12-semibold session__chip">Belajar mandiri · 1 poin per {{ SOLO_RULES.minutesPerPoint }} mnt</p>
    </header>

    <main class="session__body">
      <div class="session__chips">
        <p class="caption-12-semibold session__chip">{{ technique.name }}</p>
        <p class="caption-12-semibold session__chip" :class="{ 'session__chip--break': isBreak }">{{ statusText }}</p>
      </div>

      <div class="session__center">
        <TimerRing
          :remaining-ms="position.done ? 0 : position.remainingMs"
          :total-ms="segment.ms"
          :label="isBreak ? 'Istirahat' : 'Fokus'"
          :tone="isBreak ? 'break' : 'focus'"
        >
          dari {{ segment.ms / 60000 }} menit
        </TimerRing>
        <p class="body-14-regular d-body-16-regular session__helper" role="status">{{ helperText }}</p>
      </div>

      <div class="session__bottom">
        <section class="session__rhythm" aria-labelledby="rhythm-title">
          <div class="session__rhythm-head">
            <h2 id="rhythm-title" class="caption-12-semibold">Ritme sesi</h2>
            <p class="caption-13-regular">Sisa {{ formatDuration(position.done ? 0 : position.sessionRemainingMs) }}</p>
          </div>
          <RhythmBar :items="rhythmItems" :marker="marker" />
          <ul class="session__legend only-mobile">
            <li class="caption-12-regular"><span class="dot dot--focus" />Fokus</li>
            <li v-if="hasBreaks" class="caption-12-regular"><span class="dot dot--break" />Istirahat</li>
          </ul>
        </section>

        <div class="session__actions">
          <AppButton v-if="isBreak" class="session__skip" @click="handleSkip">Lewati istirahat</AppButton>
          <AppButton variant="secondary" class="session__end" :disabled="ended" @click="handleEnd">Akhiri sesi</AppButton>
        </div>
      </div>
    </main>

    <CheckInDialog
      :open="Boolean(active) || missedWindow !== null"
      :mode="missedWindow !== null ? 'missed' : 'ask'"
      :seconds-left="checkInSeconds"
      :number="checkInNumber"
      missed-label="Lihat riwayat"
      @answer="handleAnswer"
      @see-result="backToSolo"
    />

    <LeftTabDialog
      :open="leftTab !== null"
      :focus-min="leftTab?.focusMin ?? 0"
      :points="leftTab?.points ?? 0"
      :saved="leftTab?.saved ?? null"
      @history="backToSolo"
      @dashboard="router.replace({ name: 'dashboard' })"
    />

    <SheetDialog
      :open="exitOpen && !ended"
      role="alertdialog"
      labelledby="exit-title"
      describedby="exit-desc"
      @close="exitOpen = false"
    >
      <div class="exit">
        <h2 id="exit-title" class="heading-28 d-heading-40">Akhiri sesi?</h2>
        <p id="exit-desc" class="body-16-regular exit__muted">{{ exitText }}</p>
        <div class="exit__actions">
          <AppButton size="lg" block data-autofocus @click="exitOpen = false">Lanjut fokus</AppButton>
          <AppButton size="lg" variant="secondary" danger block @click="confirmEnd">Akhiri sesi</AppButton>
        </div>
        <p class="body-14-regular exit__muted only-desktop">Esc untuk kembali ke sesi</p>
      </div>
    </SheetDialog>
  </div>

  <div v-else class="session session--loading" aria-busy="true">
    <p class="body-16-regular session__muted">Memuat sesi…</p>
  </div>
</template>

<style scoped>
/* Ponsel dan tablet: satu layar tanpa scroll, seperti Arena */
.session {
  display: flex;
  flex-direction: column;
  width: 100%;
  max-width: var(--container-tablet);
  height: 100dvh;
  margin-inline: auto;
  padding: var(--space-56) var(--space-20) var(--space-28);
  overflow: hidden;
}

.session--loading {
  align-items: center;
  justify-content: center;
}

.session__muted {
  color: var(--text-secondary);
}

.session__body {
  display: flex;
  flex: 1;
  flex-direction: column;
  min-height: 0;
}

.session__chips {
  display: flex;
  justify-content: space-between;
  gap: var(--space-8);
}

.session__chip {
  display: flex;
  align-items: center;
  min-height: var(--tap-min);
  color: var(--text-primary);
}

.session__chip--break {
  color: var(--status-success);
}

.session__center {
  display: flex;
  flex: 1;
  flex-direction: column;
  align-items: center;
  gap: var(--space-20);
  min-height: 0;
  /* M12: ring 48 px di bawah chip, sisa ruang di bawah teks bantu */
  padding-top: var(--space-48);
}

.session__helper {
  min-height: 1lh;
  color: var(--text-secondary);
  text-align: center;
}

.session__bottom {
  display: flex;
  flex-direction: column;
  gap: var(--space-12);
}

.session__rhythm {
  display: flex;
  flex-direction: column;
  gap: var(--space-12);
  padding: var(--space-20);
  background-color: var(--bg-surface);
  border-radius: var(--radius-24);
}

.session__rhythm-head {
  display: flex;
  align-items: center;
  justify-content: space-between;
  color: var(--text-secondary);
}

.session__legend {
  display: flex;
  gap: var(--space-16);
  margin: 0;
  padding: 0;
  list-style: none;
  color: var(--text-secondary);
}

.session__legend li {
  display: flex;
  align-items: center;
  gap: var(--space-4);
}

.dot {
  width: var(--space-8);
  height: var(--space-8);
  border-radius: var(--radius-pill);
}

.dot--focus {
  background-color: var(--accent-amber);
}

.dot--break {
  background-color: var(--status-success);
}

.session__actions {
  display: flex;
  gap: var(--space-8);
}

.session__end {
  flex: 1;
}

.exit {
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: var(--space-8);
  text-align: center;
  color: var(--text-primary);
}

.exit__muted {
  color: var(--text-secondary);
}

.exit__actions {
  display: flex;
  flex-direction: column;
  gap: var(--space-12);
  width: 100%;
  margin-top: var(--space-20);
}

/* Desktop D08: header, chip di atas ring, kartu Ritme sesi berisi tombol di bawah */
@media (min-width: 1024px) {
  .session {
    max-width: none;
    padding: 0;
  }

  .session__app-header {
    display: flex;
    flex-shrink: 0;
    align-items: center;
    justify-content: space-between;
    height: var(--header-height-d);
    padding-inline: var(--space-40);
  }

  .session__body {
    gap: var(--space-24);
    padding: 0 var(--space-40) var(--space-40);
  }

  .session__chips {
    justify-content: center;
    margin-top: var(--space-24);
  }

  .session__center {
    justify-content: center;
    padding-top: 0;
  }

  .session__bottom {
    flex-direction: row;
    align-items: center;
    gap: var(--space-24);
    padding: var(--space-28);
    background-color: var(--bg-surface);
    border-radius: var(--radius-24);
  }

  .session__rhythm {
    flex: 1;
    min-width: 0;
    padding: 0;
    background: transparent;
  }

  .session__end {
    flex: none;
  }
}
</style>
