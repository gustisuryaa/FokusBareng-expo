<script setup>
import { computed } from 'vue'
import { TIERS } from '@/config/gameRules'
import teralihkanImg from '@/assets/tiers/teralihkan.png'
import terjagaImg from '@/assets/tiers/terjaga.png'
import teguhImg from '@/assets/tiers/teguh.png'
import tajamImg from '@/assets/tiers/tajam.png'
import jawaraImg from '@/assets/tiers/jawara.png'

// Lencana gelar berupa gambar (src/assets/tiers). Gelar yang belum tercapai ditampilkan abu dan pudar.
const props = defineProps({
  tier: {
    type: String,
    required: true,
    validator: (value) => TIERS.some((tier) => tier.id === value),
  },
  achieved: { type: Boolean, default: true },
  // Sisi lencana dalam px
  size: { type: Number, default: 20, validator: (value) => [20, 22, 24, 28, 32, 40, 56].includes(value) },
  // true: lencana berdiri sendiri dan perlu nama untuk pembaca layar.
  // false (bawaan): nama gelar sudah tertulis di sebelahnya.
  labelled: { type: Boolean, default: false },
})

const tierName = computed(() => TIERS.find((tier) => tier.id === props.tier)?.name ?? '')

const TIER_IMAGES = {
  teralihkan: teralihkanImg,
  terjaga: terjagaImg,
  teguh: teguhImg,
  tajam: tajamImg,
  jawara: jawaraImg,
}

const imageSrc = computed(() => TIER_IMAGES[props.tier])
// Teralihkan gelar awal, selalu dimiliki, jadi tidak pernah tampil terkunci
const locked = computed(() => !props.achieved && props.tier !== 'teralihkan')
</script>

<template>
  <span
    class="tier-badge"
    :class="{ 'tier-badge--locked': locked }"
    :style="{ '--tier-badge-size': `${size}px` }"
    :role="labelled ? 'img' : undefined"
    :aria-label="labelled ? `Gelar ${tierName}${locked ? ', belum tercapai' : ''}` : undefined"
    :aria-hidden="labelled ? undefined : 'true'"
  >
    <img class="tier-badge__img" :src="imageSrc" alt="" :width="size" :height="size" draggable="false" />
  </span>
</template>

<style scoped>
.tier-badge {
  display: inline-flex;
  flex-shrink: 0;
  align-items: center;
  justify-content: center;
  width: var(--tier-badge-size);
  height: var(--tier-badge-size);
}

.tier-badge__img {
  display: block;
  width: 100%;
  height: 100%;
  object-fit: contain;
}

.tier-badge--locked .tier-badge__img {
  filter: grayscale(1);
  opacity: var(--tier-locked-opacity);
}
</style>
