<script setup>
// Figma Landing v3 > Visual produk: Arena D03 dengan ponsel M04 (L01), ponsel saja di layar sempit (L02).
// Check-In di ponsel bisa dicoba pengunjung (state 1 sampai 4 di Figma). Angka dari gameRules.js.
import { computed, onBeforeUnmount, onMounted, ref } from 'vue'
import ScaledFrame from '@/components/landing/ScaledFrame.vue'
import ArenaScreenDesktop from '@/components/landing/ArenaScreenDesktop.vue'
import CheckInScreenPhone from '@/components/landing/CheckInScreenPhone.vue'
import DevicePhone from '@/components/landing/DevicePhone.vue'
import DeviceTablet from '@/components/landing/DeviceTablet.vue'
import { NORMAL_RULES } from '@/config/gameRules'

const TOTAL_SEC = NORMAL_RULES.defaultDurationMin * 60
const RESPONSE_SEC = NORMAL_RULES.checkIn.responseWindowMs / 1000
const END_SEC = TOTAL_SEC / 2
const START_SEC = END_SEC + 4
const SHEET_DELAY_MS = 1600

const reducedMotion = window.matchMedia?.('(prefers-reduced-motion: reduce)').matches ?? false

const remainingSec = ref(END_SEC)
const countdown = ref(RESPONSE_SEC)
const sheetOpen = ref(true)
const phase = ref('active')
const answeredSec = ref(null)
const announcement = ref('')
const timers = []
let countdownTimer = null
// Demo di Landing, bukan battle: waktu peramban cukup, tidak perlu waktu server
let openedAt = 0

const clock = computed(() => {
  const minutes = Math.floor(remainingSec.value / 60)
  return `${minutes}:${String(remainingSec.value % 60).padStart(2, '0')}`
})
const progress = computed(() => remainingSec.value / TOTAL_SEC)

function after(ms, fn) {
  timers.push(window.setTimeout(fn, ms))
}

// Dengan "kurangi gerakan" hitung mundur tidak berjalan sendiri, jadi tidak pernah habis tanpa interaksi
function openCheckIn() {
  window.clearInterval(countdownTimer)
  phase.value = 'active'
  answeredSec.value = null
  countdown.value = RESPONSE_SEC
  sheetOpen.value = true
  openedAt = Date.now()
  if (reducedMotion) return
  countdownTimer = window.setInterval(() => {
    countdown.value -= 1
    if (countdown.value > 0) return
    window.clearInterval(countdownTimer)
    phase.value = 'timeout'
    announcement.value = 'Waktu habis. Di Arena, ini berarti kalah.'
  }, 1000)
}

function answer() {
  if (phase.value !== 'active') return
  window.clearInterval(countdownTimer)
  answeredSec.value = reducedMotion ? null : Math.min(RESPONSE_SEC, Math.round((Date.now() - openedAt) / 1000))
  phase.value = 'recorded'
  announcement.value = answeredSec.value === null ? 'Tercatat. Kamu aman.' : `Tercatat dalam ${answeredSec.value} detik. Kamu aman.`
}

function retry() {
  announcement.value = ''
  openCheckIn()
}

onMounted(() => {
  if (reducedMotion) {
    openCheckIn()
    return
  }
  remainingSec.value = START_SEC
  sheetOpen.value = false
  for (let step = 1; step <= START_SEC - END_SEC; step += 1) {
    after(step * 1000, () => (remainingSec.value = START_SEC - step))
  }
  after(SHEET_DELAY_MS, openCheckIn)
})

onBeforeUnmount(() => {
  timers.forEach((id) => window.clearTimeout(id))
  window.clearInterval(countdownTimer)
})
</script>

<template>
  <div class="preview">
    <p class="visually-hidden">
      Contoh layar Arena: dua pemain online dengan timer {{ NORMAL_RULES.defaultDurationMin }} menit. Check-In di ponsel bisa dicoba,
      jawab dalam {{ RESPONSE_SEC }} detik.
    </p>
    <div class="preview__devices">
      <DeviceTablet class="preview__tablet" aria-hidden="true">
        <ScaledFrame :width="1440" :height="900">
          <ArenaScreenDesktop :clock="clock" :progress="progress" />
        </ScaledFrame>
      </DeviceTablet>
      <DevicePhone class="preview__phone">
        <ScaledFrame :width="390" :height="844">
          <CheckInScreenPhone
            :clock="clock"
            :progress="progress"
            :seconds="countdown"
            :sheet-open="sheetOpen"
            :phase="phase"
            :answered-sec="answeredSec"
            @answer="answer"
            @retry="retry"
          />
        </ScaledFrame>
      </DevicePhone>
    </div>
    <p class="preview__hint body-14-semibold">
      <i class="preview__dot" aria-hidden="true" />
      Coba jawab Check-In di ponsel ini. {{ RESPONSE_SEC }} detik.
    </p>
    <p class="visually-hidden" aria-live="polite">{{ announcement }}</p>
  </div>
</template>

<style scoped>
/* Ponsel saja (L02) */
.preview {
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: var(--space-16);
}

.preview__devices {
  display: flex;
  justify-content: center;
  width: 100%;
  padding-block: var(--space-8);
}

.preview__tablet {
  display: none;
}

.preview__phone {
  width: min(280px, 74%);
}

.preview__hint {
  display: inline-flex;
  align-items: center;
  gap: var(--space-8);
  margin: 0;
  padding: var(--space-12) var(--space-16);
  background-color: var(--accent-amber-tint);
  border-radius: var(--radius-pill);
}

.preview__dot {
  width: var(--space-8);
  height: var(--space-8);
  flex-shrink: 0;
  background-color: var(--accent-amber);
  border-radius: var(--radius-pill);
}

/* Tablet berisi layar Arena desktop, ponsel berdiri di depan sudut kanan bawahnya (L01) */
@media (min-width: 640px) {
  .preview {
    align-items: flex-start;
  }

  .preview__devices {
    position: relative;
    display: block;
    padding-block: 0 9%;
  }

  .preview__tablet {
    display: block;
    width: 92%;
  }

  .preview__phone {
    position: absolute;
    right: 0;
    bottom: 0;
    width: 28%;
    /* Ponsel berada di depan tablet: satu-satunya bayangan di hero, penanda lapisan */
    filter: drop-shadow(var(--shadow-menu));
  }
}
</style>
