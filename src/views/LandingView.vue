<script setup>
import BrandLogo from '@/components/ui/BrandLogo.vue'
// Figma: Landing page v2 (165:236), L01 desktop 1440, L02 mobile 390. Pengguna yang sudah masuk diarahkan router ke Dasbor.
// Angka aturan dibaca dari gameRules.js supaya ikut berubah bila angka [USULAN] diganti.
import { computed, nextTick, onBeforeUnmount, onMounted, ref } from 'vue'
import AppButton from '@/components/ui/AppButton.vue'
import ArenaPreview from '@/components/landing/ArenaPreview.vue'
import TierBadge from '@/components/profile/TierBadge.vue'
import RhythmBar from '@/components/solo/RhythmBar.vue'
import { useIsDesktop } from '@/composables/useMediaQuery'
import { NORMAL_RULES, SOLO_RULES, TIERS } from '@/config/gameRules'
import { vReveal } from '@/directives/reveal'
import { reloadFromTop } from '@/lib/reloadPage'

const NAV_SECTIONS = [
  { id: 'cara-main', label: 'Cara main' },
  { id: 'aturan', label: 'Aturan' },
  { id: 'gelar', label: 'Gelar' },
]
// Section aktif = yang batas atasnya terakhir melewati 35% tinggi layar; tetap Gelar sampai paling bawah
const ACTIVE_LINE = 0.35
const activeId = ref(null)
const linkEls = ref({})
const indicator = ref({ x: 0, width: 0 })
const snap = ref(false)
const mobileMenuOpen = ref(false)

function updateActive() {
  let current = null
  for (const { id } of NAV_SECTIONS) {
    const el = document.getElementById(id)
    if (el && el.getBoundingClientRect().top <= window.innerHeight * ACTIVE_LINE) current = id
  }
  // Dari tidak ada ke ada: langsung pindah tanpa meluncur dari kiri
  snap.value = activeId.value === null
  activeId.value = current
  moveIndicator()
}

function moveIndicator() {
  const link = linkEls.value[activeId.value]
  if (!link || link.offsetWidth === 0) return
  indicator.value = { x: link.offsetLeft, width: link.offsetWidth }
}

function onKeydown(event) {
  if (event.key === 'Escape' && mobileMenuOpen.value) {
    mobileMenuOpen.value = false
  }
}

onMounted(async () => {
  await nextTick()
  updateActive()
  document.fonts?.ready.then(updateActive)
  window.addEventListener('scroll', updateActive, { passive: true })
  window.addEventListener('resize', updateActive)
  window.addEventListener('keydown', onKeydown)
})

onBeforeUnmount(() => {
  window.removeEventListener('scroll', updateActive)
  window.removeEventListener('resize', updateActive)
  window.removeEventListener('keydown', onKeydown)
})

const rules = NORMAL_RULES
const isDesktop = useIsDesktop()
const responseSec = rules.checkIn.responseWindowMs / 1000
const toleranceSec = rules.disconnectToleranceMs / 1000

const durationText = computed(() => {
  const list = rules.durationsMin
  return `${list.slice(0, -1).join(', ')}, atau ${list.at(-1)} menit`
})

const steps = [
  { title: 'Buat room', body: `Pilih durasi ${durationText.value}, lalu kirim tautan undangan ke satu teman.` },
  { title: 'Tulis Notes', body: `Masing-masing menulis taruhan, maksimal ${rules.notes.maxLength} karakter. Notes terkunci begitu battle mulai.` },
  { title: 'Jaga fokus', body: `Layar harus tetap menyala. Check-In muncul acak dan wajib dijawab dalam ${responseSec} detik.` },
  { title: 'Lihat hasil', body: 'Yang melewatkan Check-In atau keluar dari Arena kalah, lalu membaca Notes pemenang.' },
]

const refereeRules = [
  { text: `Tidak menjawab Check-In dalam ${responseSec} detik`, outcome: 'Kalah' },
  { text: 'Keluar dari Arena sebelum timer habis', outcome: 'Kalah' },
  { text: `Terputus lebih dari ${toleranceSec} detik`, outcome: 'Kalah' },
  { text: 'Dua pemain melewatkan Check-In yang sama', outcome: 'Seri' },
  { text: 'Timer habis dan dua-duanya bertahan', outcome: 'Seri' },
]

const pointsText = `Battle penuh: menang +${rules.points.win} · seri +${rules.points.draw} · kalah +${rules.points.lose}, berkurang bila berakhir lebih cepat · Mandiri +1 / ${SOLO_RULES.minutesPerPoint} mnt`

const MINUTE = 60_000
function rhythmOf(technique) {
  const focusMin = technique.focusMin ?? SOLO_RULES.defaultBlockMin
  const items = []
  for (let round = 0; round < technique.rounds; round += 1) {
    items.push({ kind: 'focus', ms: focusMin * MINUTE })
    if (technique.breakMin > 0) items.push({ kind: 'break', ms: technique.breakMin * MINUTE })
  }
  return items
}

function techniqueCaption(technique) {
  if (technique.breakMin === 0) return 'Tanpa jeda'
  return `${technique.focusMin}/${technique.breakMin} × ${technique.rounds}`
}

const techniques = SOLO_RULES.techniques.map((technique) => ({
  id: technique.id,
  name: technique.name,
  caption: techniqueCaption(technique),
  items: rhythmOf(technique),
}))

function tierBadgeSize(tierId) {
  if (isDesktop.value) {
    if (tierId === 'jawara') return 56
    if (tierId === 'tajam' || tierId === 'teguh') return 40
    return 32
  }
  return tierId === 'jawara' ? 40 : 28
}
</script>

<template>
  <div class="landing">
    <a href="#main-content" class="landing__skip body-14-semibold">Lewati ke konten utama</a>
    <!-- Garis progres gulir, seperti sisa waktu timer. Hanya di peramban yang mendukung animation-timeline. -->
    <div class="landing__progress" aria-hidden="true" />
    <header class="landing__nav">
      <a href="/" class="landing__brand" aria-label="FokusBareng, muat ulang halaman" @click="reloadFromTop">
        <BrandLogo class="title-20 d-heading-24" />
      </a>
      <nav class="landing__nav-actions" aria-label="Navigasi utama">
        <ul class="landing__links only-desktop">
          <li
            class="landing__indicator"
            :class="{ 'is-visible': activeId, 'is-snap': snap }"
            :style="{ width: `${indicator.width}px`, transform: `translateX(${indicator.x}px)` }"
            aria-hidden="true"
          />
          <li v-for="section in NAV_SECTIONS" :key="section.id">
            <a
              :ref="(el) => (linkEls[section.id] = el)"
              :href="`#${section.id}`"
              class="body-14-semibold"
              :class="{ 'is-active': activeId === section.id }"
              :aria-current="activeId === section.id ? 'location' : undefined"
            >{{ section.label }}</a>
          </li>
        </ul>
        <button
          type="button"
          class="landing__menu-btn body-14-semibold only-mobile"
          :aria-expanded="mobileMenuOpen"
          aria-controls="landing-mobile-nav"
          @click="mobileMenuOpen = !mobileMenuOpen"
        >
          {{ mobileMenuOpen ? 'Tutup' : 'Menu' }}
        </button>
        <!-- Di ponsel Masuk pindah ke Menu supaya header muat di lebar 360 px -->
        <RouterLink :to="{ name: 'login' }" class="landing__pill landing__pill--secondary body-14-semibold only-desktop">Masuk</RouterLink>
        <RouterLink :to="{ name: 'register' }" class="landing__pill landing__pill--primary body-14-semibold">Daftar</RouterLink>
      </nav>
    </header>

    <nav
      v-if="mobileMenuOpen"
      id="landing-mobile-nav"
      class="landing__mobile-drawer only-mobile"
      aria-label="Navigasi bagian"
    >
      <a
        v-for="section in NAV_SECTIONS"
        :key="section.id"
        :href="`#${section.id}`"
        class="landing__mobile-link body-16-semibold"
        :class="{ 'is-active': activeId === section.id }"
        @click="mobileMenuOpen = false"
      >
        {{ section.label }}
      </a>
      <RouterLink :to="{ name: 'login' }" class="landing__mobile-link body-16-semibold">Masuk</RouterLink>
    </nav>

    <main id="main-content">
      <section class="landing__hero landing__wrap" aria-labelledby="hero-title">
        <div class="landing__hero-text">
          <h1 id="hero-title" class="heading-40 d-display-56">Fokus bareng teman. Yang lengah duluan, kalah.</h1>
          <p class="body-16-regular landing__muted landing__lead">
            Buat room, kirim tautan, lalu jaga layar tetap menyala sampai timer habis. Check-In muncul acak supaya
            kalian benar-benar belajar. Yang kalah menjalankan Notes pemenang, misalnya traktir es teh di kantin FTI.
          </p>
          <div class="landing__cta">
            <AppButton :to="{ name: 'register' }">Buat room</AppButton>
            <AppButton variant="secondary" :to="{ hash: '#cara-main' }">Lihat cara main</AppButton>
          </div>
          <p class="caption-13-regular landing__muted">
            Untuk mahasiswa Informatika UII. Jalan di peramban ponsel dan laptop, tanpa instal.
          </p>
        </div>
        <ArenaPreview class="landing__visual" />
      </section>

      <section id="cara-main" class="landing__band landing__band--surface landing__band--compact" aria-labelledby="steps-title">
        <div class="landing__wrap landing__stack">
          <div v-reveal class="landing__heading">
            <h2 id="steps-title" class="heading-28 d-heading-40">Empat langkah, satu timer.</h2>
          </div>
          <ol v-reveal class="landing__steps">
            <li v-for="(step, index) in steps" :key="step.title" class="landing__step" :style="{ '--i': index }">
              <div class="landing__step-head">
                <span class="title-20 d-heading-24 landing__amber">{{ String(index + 1).padStart(2, '0') }}</span>
                <span class="landing__step-bar" aria-hidden="true">
                  <span class="landing__step-fill" :style="{ width: `${(index + 1) * 25}%` }" />
                </span>
              </div>
              <h3 class="title-20">{{ step.title }}</h3>
              <p class="body-14-regular landing__muted">{{ step.body }}</p>
            </li>
          </ol>
        </div>
      </section>

      <section id="aturan" class="landing__band" aria-labelledby="rules-title">
        <div class="landing__wrap landing__split">
          <div v-reveal class="landing__heading landing__side">
            <h2 id="rules-title" class="heading-28 d-heading-40">Wasitnya otomatis, jadi tidak ada debat.</h2>
            <p class="body-14-regular d-body-16-regular landing__muted">
              Setiap jawaban Check-In dicatat dengan waktu server. Hasil battle ditentukan dari catatan itu, bukan dari
              pengakuan pemain.
            </p>
          </div>
          <div class="landing__ledger">
            <div class="landing__ledger-head caption-12-semibold landing__muted" aria-hidden="true">
              <span>Kondisi di Arena</span>
              <span>Keputusan wasit</span>
            </div>
            <ul v-reveal class="landing__rules">
              <li
                v-for="(rule, index) in refereeRules"
                :key="rule.text"
                :style="{ '--row': index }"
                class="landing__rule"
                :class="{ 'landing__rule--draw': rule.outcome === 'Seri' }"
              >
                <span class="body-16-semibold">{{ rule.text }}</span>
                <span
                  class="landing__outcome caption-12-semibold"
                  :class="rule.outcome === 'Kalah' ? 'landing__outcome--danger' : 'landing__outcome--draw'"
                >
                  {{ rule.outcome }}
                </span>
              </li>
            </ul>
          </div>
        </div>
      </section>

      <section id="gelar" class="landing__band landing__band--surface" aria-labelledby="tiers-title">
        <div class="landing__wrap landing__stack">
          <div class="landing__tiers-head">
            <div v-reveal class="landing__heading">
              <h2 id="tiers-title" class="heading-28 d-heading-40">
                Kumpulkan poin tiap sesi, <br class="only-desktop" />naikkan gelarmu.
              </h2>
            </div>
            <p class="caption-13-regular landing__muted">{{ pointsText }}</p>
          </div>
          <ol v-reveal class="landing__tiers">
            <li
              v-for="(tier, index) in TIERS"
              :key="tier.id"
              class="landing__tier"
              :class="`landing__tier--${tier.id}`"
              :style="{ '--tier-step': index }"
            >
              <TierBadge :tier="tier.id" :size="tierBadgeSize(tier.id)" />
              <span class="landing__tier-text">
                <span class="body-16-semibold d-title-20" :class="{ 'landing__jawara': tier.id === 'jawara' }">{{ tier.name }}</span>
                <span class="caption-13-regular landing__muted">{{ tier.minPoints }} poin</span>
              </span>
            </li>
          </ol>
        </div>
      </section>

      <section class="landing__band landing__band--compact" aria-labelledby="solo-title">
        <div class="landing__wrap landing__split landing__split--center">
          <div v-reveal class="landing__heading landing__side">
            <h2 id="solo-title" class="heading-28 d-heading-40">Belum ada lawan? Fokus sendiri dulu.</h2>
            <p class="body-14-regular d-body-16-regular landing__muted">
              Pilih ritme belajar, nyalakan timer, dan Check-In acak tetap jalan supaya kamu jujur ke diri sendiri.
            </p>
            <div class="landing__solo-cta only-desktop">
              <AppButton variant="secondary" :to="{ name: 'register', query: { redirect: '/mandiri' } }">
                Coba belajar mandiri
              </AppButton>
            </div>
          </div>
          <div v-reveal class="landing__rhythms">
            <div
              v-for="(technique, index) in techniques"
              :key="technique.id"
              class="landing__rhythm"
              :style="{ '--i': index }"
            >
              <div class="landing__rhythm-head">
                <span class="body-16-semibold">{{ technique.name }}</span>
                <span class="caption-12-semibold landing__muted">{{ technique.caption }}</span>
              </div>
              <div class="landing__rhythm-fill">
                <RhythmBar :items="technique.items" highlight />
              </div>
            </div>
            <div class="landing__legend caption-12-regular landing__muted" aria-hidden="true">
              <span><i class="landing__swatch landing__swatch--focus" />Fokus</span>
              <span><i class="landing__swatch" />Istirahat</span>
            </div>
            <div class="only-mobile">
              <AppButton variant="secondary" block :to="{ name: 'register', query: { redirect: '/mandiri' } }">
                Coba belajar mandiri
              </AppButton>
            </div>
          </div>
        </div>
      </section>

      <section class="landing__band landing__band--surface landing__final" aria-labelledby="final-title">
        <div v-reveal class="landing__wrap landing__final-inner">
          <h2 id="final-title" class="heading-28 d-heading-48">Mulai satu sesi hari ini.</h2>
          <p class="body-14-regular d-body-16-regular landing__muted">
            Buat room sekarang dan kirim tautannya ke teman sekelas.
          </p>
          <div class="landing__final-cta">
            <AppButton :to="{ name: 'register' }">Buat room</AppButton>
          </div>
        </div>
      </section>
    </main>

    <footer class="landing__footer">
      <div class="landing__footer-left">
        <BrandLogo class="title-20 d-heading-24" />
        <p class="caption-12-regular d-caption-13-regular landing__muted">Proyek MPTI dan PABW · Informatika UII · 2026</p>
      </div>
      <p class="caption-12-regular d-caption-13-regular landing__muted">Kelompok 6 · E-Duel</p>
    </footer>
  </div>
</template>

<style scoped>
.landing {
  --landing-gutter: var(--space-20);
  --landing-band: 64px;
  --landing-content: 1200px;

  min-height: 100dvh;
  background-color: var(--bg-base);
  color: var(--text-primary);
}

.landing__skip {
  position: absolute;
  top: var(--space-12);
  left: var(--space-12);
  z-index: var(--z-toast);
  padding: var(--space-12) var(--space-16);
  background-color: var(--accent-amber);
  color: var(--text-on-accent);
  border-radius: var(--radius-pill);
  text-decoration: none;
  transform: translateY(-200%);
}

.landing__skip:focus-visible {
  transform: translateY(0);
}

.landing__wrap {
  width: 100%;
  max-width: calc(var(--landing-content) + 2 * var(--landing-gutter));
  margin-inline: auto;
  padding-inline: var(--landing-gutter);
}

.landing__muted {
  color: var(--text-secondary);
}

.landing__amber {
  color: var(--accent-amber);
}

.landing__jawara {
  color: var(--accent-jawara);
}

/* Jarak dan padding header dirapatkan di ponsel supaya tetap muat di lebar 320 px; dikembalikan di desktop */
.landing__nav {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: var(--space-8);
  padding: var(--space-16) var(--landing-gutter);
  background-color: var(--bg-base);
}

.landing__brand {
  display: inline-flex;
  align-items: center;
  min-height: var(--tap-min);
  border-radius: var(--radius-12);
  text-decoration: none;
}

.landing__nav-actions {
  display: flex;
  align-items: center;
  gap: var(--space-4);
}

.landing__nav-actions .landing__pill {
  padding-inline: var(--space-12);
}

.landing__links {
  position: relative;
  display: flex;
  gap: var(--space-8);
  margin: 0 var(--space-12) 0 0;
  padding: 0;
  list-style: none;
}

.landing__links .landing__indicator {
  position: absolute;
  bottom: 4px;
  left: 0;
  height: 2px;
  background-color: var(--accent-amber);
  border-radius: var(--radius-pill);
  opacity: 0;
}

.landing__links .landing__indicator.is-visible {
  opacity: 1;
}

.landing__links .landing__indicator.is-snap {
  transition: none;
}

@media (prefers-reduced-motion: no-preference) {
  .landing__links .landing__indicator {
    transition:
      transform var(--motion-base) var(--ease-out),
      width var(--motion-base) var(--ease-out),
      opacity var(--motion-fast) var(--ease-out);
  }
}

.landing__links a {
  position: relative;
  z-index: 1;
  display: inline-flex;
  align-items: center;
  min-height: var(--tap-min);
  padding-inline: var(--space-12);
  color: var(--text-secondary);
  text-decoration: none;
  transition: color var(--motion-fast) var(--ease-out);
}

.landing__links a:hover,
.landing__links a.is-active {
  color: var(--text-primary);
}

.landing__links a:focus-visible,
.landing__pill:focus-visible,
.landing__menu-btn:focus-visible,
.landing__mobile-link:focus-visible,
.landing__brand:focus-visible {
  outline: var(--focus-ring-width) solid var(--text-primary);
  outline-offset: var(--focus-ring-offset);
  border-radius: var(--radius-pill);
}

.landing__menu-btn {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  min-height: var(--tap-min);
  padding-inline: var(--space-12);
  background: transparent;
  border: var(--line-width) solid var(--line-input);
  border-radius: var(--radius-pill);
  color: var(--text-primary);
}

.landing__mobile-drawer {
  display: flex;
  flex-direction: column;
  gap: var(--space-4);
  padding: var(--space-8) var(--landing-gutter) var(--space-16);
  background-color: var(--bg-surface);
  border-bottom: var(--line-width) solid var(--line-subtle);
}

.landing__mobile-link {
  display: flex;
  align-items: center;
  min-height: var(--tap-min);
  padding-inline: var(--space-12);
  border-radius: var(--radius-12);
  color: var(--text-secondary);
  text-decoration: none;
}

.landing__mobile-link.is-active {
  background-color: var(--bg-elevated);
  color: var(--text-primary);
}

.landing__pill {
  display: inline-flex;
  align-items: center;
  height: var(--tap-min);
  padding-inline: var(--space-16);
  border: var(--line-width) solid transparent;
  border-radius: var(--radius-pill);
  text-decoration: none;
  white-space: nowrap;
  transition: background-color var(--motion-fast) var(--ease-out);
}

.landing__pill--primary {
  background-color: var(--accent-amber);
  color: var(--text-on-accent);
}

.landing__pill--primary:active {
  background-color: var(--accent-amber-pressed);
}

.landing__pill--secondary {
  border-color: var(--line-input);
  color: var(--text-primary);
}

.landing__pill--secondary:active,
.landing__menu-btn:active {
  background-color: var(--bg-pressed);
}

@media (hover: hover) {
  .landing__pill--primary:hover {
    background-color: var(--accent-amber-hover);
  }

  .landing__pill--secondary:hover,
  .landing__menu-btn:hover {
    background-color: var(--bg-elevated);
  }
}

.landing__hero {
  display: flex;
  flex-direction: column;
  gap: var(--space-24);
  padding-top: var(--space-28);
  padding-bottom: var(--landing-band);
}

.landing__hero-text {
  display: flex;
  flex-direction: column;
  gap: var(--space-24);
}

.landing__hero-text h1,
.landing__heading h2,
.landing__step h3 {
  margin: 0;
}

.landing__hero-text p,
.landing__heading p,
.landing__step p,
.landing__final p {
  margin: 0;
}

.landing__cta {
  display: flex;
  flex-direction: column;
  gap: var(--space-12);
}

.landing__visual {
  margin-top: var(--space-16);
}

.landing__band {
  padding-block: var(--landing-band);
  scroll-margin-top: var(--space-16);
}

.landing__band--compact {
  padding-block: 56px;
}

.landing__band--surface {
  background-color: var(--bg-surface);
}

.landing__stack {
  display: flex;
  flex-direction: column;
  gap: var(--space-28);
}

.landing__heading {
  display: flex;
  flex-direction: column;
  gap: var(--space-12);
}

.landing__split {
  display: flex;
  flex-direction: column;
  gap: var(--space-28);
}

.landing__steps {
  display: grid;
  grid-template-columns: 1fr;
  margin: 0;
  padding: 0;
  list-style: none;
  background-color: var(--bg-base);
  border: var(--line-width) solid var(--line-subtle);
  border-radius: var(--radius-20);
  overflow: hidden;
}

.landing__step {
  display: flex;
  flex-direction: column;
  gap: var(--space-8);
  padding: var(--space-20);
}

.landing__step:not(:first-child) {
  border-top: var(--line-width) solid var(--bg-pressed);
}

.landing__step-head {
  display: flex;
  align-items: center;
  gap: var(--space-12);
  margin-bottom: var(--space-4);
}

.landing__step-bar {
  position: relative;
  flex: 1;
  height: 3px;
  background-color: var(--line-subtle);
  border-radius: var(--radius-pill);
  overflow: hidden;
}

.landing__step-fill {
  display: block;
  height: 100%;
  background-color: var(--accent-amber);
  border-radius: var(--radius-pill);
}

.landing__ledger {
  background-color: var(--bg-surface);
  border: var(--line-width) solid var(--line-subtle);
  border-radius: var(--radius-20);
  overflow: hidden;
}

.landing__ledger-head {
  display: none;
  align-items: center;
  justify-content: space-between;
  padding: var(--space-12) var(--space-24);
  background-color: var(--bg-elevated);
  border-bottom: var(--line-width) solid var(--bg-pressed);
}

.landing__rules {
  display: flex;
  flex-direction: column;
  margin: 0;
  padding: 0;
  list-style: none;
}

.landing__rule {
  display: flex;
  flex-direction: column-reverse;
  align-items: flex-start;
  gap: var(--space-8);
  padding: var(--space-16) var(--space-20);
}

.landing__rule:not(:first-child) {
  border-top: var(--line-width) solid var(--bg-pressed);
}

.landing__outcome {
  display: inline-flex;
  align-items: center;
  padding: var(--space-4) var(--space-12);
  border-radius: var(--radius-pill);
  white-space: nowrap;
}

.landing__outcome--danger {
  background-color: color-mix(in srgb, var(--status-danger) 14%, transparent);
  color: var(--status-danger);
}

.landing__outcome--draw {
  background-color: var(--bg-elevated);
  color: var(--text-secondary);
}

.landing__tiers-head {
  display: flex;
  flex-direction: column;
  gap: var(--space-12);
}

.landing__tiers {
  display: grid;
  grid-template-columns: 1fr;
  gap: var(--space-12);
  margin: 0;
  padding: 0;
  list-style: none;
}

.landing__tier {
  display: flex;
  align-items: center;
  gap: var(--space-16);
  padding: var(--space-16) var(--space-20);
  background-color: var(--bg-elevated);
  border: var(--line-width) solid transparent;
  border-radius: var(--radius-16);
}

.landing__tier--teralihkan {
  background-color: var(--bg-base);
  border-color: var(--line-subtle);
}

.landing__tier--tajam {
  border-color: color-mix(in srgb, var(--accent-amber) 40%, transparent);
}

.landing__tier--jawara {
  background-color: color-mix(in srgb, var(--accent-jawara) 10%, var(--bg-elevated));
  border-width: var(--line-width-strong);
  border-color: var(--accent-jawara);
}

.landing__tier-text {
  display: flex;
  flex: 1;
  align-items: center;
  justify-content: space-between;
  gap: var(--space-8);
}

.landing__rhythms {
  display: flex;
  flex-direction: column;
  gap: var(--space-24);
  padding: var(--space-24);
  background-color: var(--bg-surface);
  border: var(--line-width) solid var(--line-subtle);
  border-radius: var(--radius-20);
}

.landing__rhythm {
  display: flex;
  flex-direction: column;
  gap: var(--space-12);
}

.landing__rhythm-head {
  display: flex;
  align-items: center;
  justify-content: space-between;
}

.landing__legend {
  display: flex;
  gap: var(--space-20);
  padding-top: var(--space-4);
}

.landing__legend span {
  display: inline-flex;
  align-items: center;
  gap: var(--space-8);
}

.landing__swatch {
  width: var(--space-8);
  height: var(--space-8);
  background-color: var(--line-input);
  border-radius: var(--radius-pill);
}

.landing__swatch--focus {
  background-color: var(--accent-amber);
}

.landing__final {
  padding-block: 72px;
}

.landing__final-inner {
  display: flex;
  flex-direction: column;
  gap: var(--space-16);
}

.landing__final-inner h2 {
  margin: 0;
}

.landing__final-cta {
  display: flex;
  flex-direction: column;
  padding-top: var(--space-8);
}

.landing__footer {
  display: flex;
  flex-direction: column;
  gap: var(--space-8);
  padding: var(--space-32) var(--landing-gutter);
}

.landing__footer p,
.landing__footer-left p {
  margin: 0;
}

.landing__footer-left {
  display: flex;
  flex-direction: column;
  gap: var(--space-8);
}

.landing__progress {
  display: none;
}

@supports (animation-timeline: scroll()) {
  @media (prefers-reduced-motion: no-preference) {
    .landing__progress {
      position: fixed;
      inset: 0 0 auto;
      z-index: var(--z-menu);
      display: block;
      height: var(--progress-height);
      background-color: var(--accent-amber);
      transform: scaleX(0);
      transform-origin: left;
      pointer-events: none;
      animation: landing-progress linear both;
      animation-timeline: scroll(root);
    }
  }
}

@keyframes landing-progress {
  to {
    transform: scaleX(1);
  }
}

@media (prefers-reduced-motion: no-preference) {
  /* Judul section: satu gerak masuk per section, bukan per elemen (design_terbaru.md bagian 7) */
  .landing__heading.reveal,
  .landing__final-inner.reveal {
    opacity: 0;
    transform: translateY(var(--space-16));
    transition:
      opacity 480ms var(--ease-out),
      transform 480ms var(--ease-out);
  }

  .landing__heading.reveal.is-visible,
  .landing__final-inner.reveal.is-visible {
    opacity: 1;
    transform: none;
  }

  /* Cara main: bar timer berjalan dari langkah 1 ke 4, tiap langkah menyala saat bar-nya terisi */
  .landing__steps.reveal .landing__step-fill {
    transform: scaleX(0);
    transform-origin: left;
    transition: transform 640ms var(--ease-out);
    transition-delay: calc(var(--i, 0) * 260ms + 120ms);
  }

  .landing__steps.reveal.is-visible .landing__step-fill {
    transform: scaleX(1);
  }

  .landing__steps.reveal .landing__step h3,
  .landing__steps.reveal .landing__step p {
    opacity: 0.32;
    transition: opacity 420ms var(--ease-out);
    transition-delay: calc(var(--i, 0) * 260ms + 360ms);
  }

  .landing__steps.reveal.is-visible .landing__step h3,
  .landing__steps.reveal.is-visible .landing__step p {
    opacity: 1;
  }

  /* Aturan: wasit mengecap keputusan baris demi baris */
  .landing__rules.reveal .landing__outcome {
    opacity: 0;
    transform: scale(0.8);
    transition:
      opacity 220ms var(--ease-out),
      transform 360ms var(--ease-stamp);
    transition-delay: calc(var(--row, 0) * 150ms + 250ms);
  }

  .landing__rules.reveal.is-visible .landing__outcome {
    opacity: 1;
    transform: none;
  }

  /* Gelar: tangga dinaiki dari Teralihkan ke Jawara, Jawara memantul sekali di puncak */
  .landing__tiers.reveal .landing__tier {
    opacity: 0;
    transform: translateY(var(--space-24));
    transition:
      opacity 400ms var(--ease-out),
      transform 520ms var(--ease-out);
    transition-delay: calc(var(--tier-step, 0) * 120ms + 100ms);
  }

  .landing__tiers.reveal.is-visible .landing__tier {
    opacity: 1;
    transform: none;
  }

  .landing__tiers.reveal.is-visible .landing__tier--jawara :deep(img) {
    animation: landing-crown 520ms var(--ease-stamp) 1000ms both;
  }

  @keyframes landing-crown {
    40% {
      transform: scale(1.12);
    }

    100% {
      transform: none;
    }
  }

  .landing__rhythms.reveal .landing__rhythm-fill {
    clip-path: inset(0 100% 0 0);
    transition: clip-path 780ms var(--ease-out);
    transition-delay: calc(var(--i, 0) * 140ms + 100ms);
  }

  .landing__rhythms.reveal.is-visible .landing__rhythm-fill {
    clip-path: inset(0 0 0 0);
  }
}

@media (min-width: 640px) {
  .landing {
    --landing-gutter: var(--space-32);
    --landing-band: 76px;
  }

  .landing__cta,
  .landing__final-cta {
    flex-direction: row;
  }

  .landing__visual {
    max-width: 560px;
  }

  .landing__steps {
    grid-template-columns: repeat(2, minmax(0, 1fr));
  }

  .landing__step:nth-child(2) {
    border-top: none;
  }

  .landing__step:nth-child(even) {
    border-left: var(--line-width) solid var(--bg-pressed);
  }

  .landing__ledger-head {
    display: flex;
  }

  .landing__rule {
    flex-direction: row;
    align-items: center;
    justify-content: space-between;
  }

  .landing__tiers {
    grid-template-columns: repeat(2, minmax(0, 1fr));
  }

  .landing__tier--jawara {
    grid-column: 1 / -1;
    padding: var(--space-20) var(--space-24);
  }
}

@media (min-width: 1024px) {
  .landing {
    /* 120 px di 1440 seperti Figma, menyempit di laptop kecil supaya mockup tidak ikut mengecil */
    --landing-gutter: clamp(var(--space-40), 8.3vw, 120px);
    --landing-band: 96px;
  }

  /* 40 px di 1440 seperti L01, lalu ikut menengah di layar lebih lebar supaya sejajar dengan isi */
  .landing__nav,
  .landing__footer {
    padding-inline: max(var(--space-40), calc((100% - 1360px) / 2));
  }

  .landing__nav {
    gap: var(--space-12);
  }

  .landing__nav-actions {
    gap: var(--space-8);
  }

  .landing__nav-actions .landing__pill {
    padding-inline: var(--space-16);
  }

  /* Menempel hanya di desktop, tempat indikator tab terlihat; di ponsel tidak memakan layar */
  .landing__nav {
    position: sticky;
    top: 0;
    z-index: var(--z-menu);
    height: var(--header-height-d);
  }

  /* Frosted: isi halaman samar terlihat di belakang header. Pengecualian glassmorphism di design_terbaru.md bagian 7. */
  @supports (backdrop-filter: blur(1px)) or (-webkit-backdrop-filter: blur(1px)) {
    .landing__nav {
      background-color: var(--nav-frost-bg);
      -webkit-backdrop-filter: blur(var(--nav-frost-blur)) saturate(140%);
      backdrop-filter: blur(var(--nav-frost-blur)) saturate(140%);
    }
  }

  /* Pengguna yang meminta transparansi dikurangi tetap mendapat latar pekat */
  @media (prefers-reduced-transparency: reduce) {
    .landing__nav {
      background-color: var(--bg-base);
      -webkit-backdrop-filter: none;
      backdrop-filter: none;
    }
  }

  .landing__band {
    scroll-margin-top: calc(var(--header-height-d) + var(--space-8));
  }

  .landing__band--compact {
    padding-block: 80px;
  }

  .landing__hero {
    display: grid;
    grid-template-columns: minmax(0, 480fr) minmax(0, 664fr);
    align-items: center;
    gap: clamp(var(--space-32), 4.5vw, var(--space-56));
    padding-top: var(--space-48);
    padding-bottom: 88px;
  }

  .landing__hero-text {
    gap: var(--space-20);
  }

  .landing__hero-text h1 {
    font-size: clamp(44px, 3.9vw, 56px);
  }

  .landing__lead {
    max-width: 460px;
  }

  .landing__cta {
    margin-top: var(--space-12);
    margin-bottom: var(--space-12);
  }

  .landing__visual {
    max-width: none;
    margin-top: 0;
  }

  .landing__stack {
    gap: var(--space-40);
  }

  .landing__heading {
    gap: var(--space-16);
  }

  .landing__split {
    display: grid;
    grid-template-columns: minmax(280px, 38%) minmax(0, 1fr);
    align-items: start;
    gap: clamp(var(--space-32), 5vw, 72px);
  }

  .landing__split--center {
    align-items: center;
  }

  .landing__steps {
    grid-template-columns: repeat(4, minmax(0, 1fr));
  }

  .landing__step {
    padding: var(--space-28) var(--space-24);
  }

  .landing__step:not(:first-child) {
    border-top: none;
    border-left: var(--line-width) solid var(--bg-pressed);
  }

  .landing__rule {
    padding: var(--space-20) var(--space-24);
  }

  .landing__tiers-head {
    flex-direction: row;
    align-items: flex-end;
    justify-content: space-between;
  }

  .landing__tiers {
    grid-template-columns: repeat(4, minmax(0, 1fr)) minmax(0, 1.18fr);
    align-items: end;
    gap: var(--space-16);
  }

  .landing__tier {
    flex-direction: column;
    align-items: flex-start;
    justify-content: space-between;
    gap: var(--space-20);
    min-height: calc(156px + var(--tier-step, 0) * 18px);
    padding: var(--space-24);
    border-radius: var(--radius-20);
  }

  .landing__tier--jawara {
    grid-column: auto;
    padding: var(--space-28) var(--space-24);
  }

  .landing__tier-text {
    flex: 0 0 auto;
    flex-direction: column;
    align-items: flex-start;
    gap: var(--space-4);
  }

  .landing__solo-cta {
    padding-top: var(--space-16);
  }

  .landing__rhythms {
    gap: var(--space-28);
    padding: var(--space-32);
  }

  .landing__final {
    padding-block: 88px;
  }

  .landing__final-inner {
    align-items: center;
    gap: var(--space-20);
    text-align: center;
  }

  .landing__final-cta {
    padding-top: var(--space-12);
  }

  .landing__footer {
    flex-direction: row;
    align-items: center;
    justify-content: space-between;
    padding-block: var(--space-32);
  }

  .landing__footer-left {
    flex-direction: row;
    align-items: center;
    gap: var(--space-20);
  }
}
</style>
