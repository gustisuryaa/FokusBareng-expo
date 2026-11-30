<script setup>
// Sesi mandiri dihentikan karena tab ditinggal terlalu lama saat Fokus. Senada dengan "Waktu habis" (M14, D09).
// Belum ada di Figma; teks perlu disusulkan ke frame Belajar Mandiri.
import { computed } from 'vue'
import AppButton from '@/components/ui/AppButton.vue'
import AppIcon from '@/components/ui/AppIcon.vue'
import SheetDialog from '@/components/ui/SheetDialog.vue'
import { SOLO_RULES } from '@/config/gameRules'

const props = defineProps({
  open: { type: Boolean, default: false },
  focusMin: { type: Number, default: 0 },
  points: { type: Number, default: 0 },
  // null = masih menyimpan, true = tersimpan, false = gagal
  saved: { type: Boolean, default: null },
})
defineEmits(['history', 'dashboard'])

const toleranceSec = SOLO_RULES.leaveTabToleranceMs / 1000

const resultText = computed(() => {
  if (props.focusMin < 1) return 'Belum ada menit fokus yang bisa dicatat.'
  if (props.saved === null) return 'Menyimpan sesi…'
  if (props.saved === false) return 'Sesi gagal disimpan.'
  const points = props.points > 0 ? `, +${props.points} poin` : ''
  return `${props.focusMin} menit fokus tersimpan${points}.`
})
</script>

<template>
  <SheetDialog :open="open" role="alertdialog" labelledby="left-tab-title" describedby="left-tab-desc" :dismissible="false">
    <div class="left-tab">
      <p class="caption-12-semibold left-tab__label">
        <AppIcon name="alert" :size="16" />
        Keluar tab
      </p>
      <h2 id="left-tab-title" class="heading-28 d-heading-40">Sesi dihentikan</h2>
      <p id="left-tab-desc" class="body-16-regular left-tab__muted">
        Kamu meninggalkan tab lebih dari {{ toleranceSec }} detik saat fokus. Menit di luar tab tidak dihitung.
      </p>
      <p class="body-16-semibold" role="status">{{ resultText }}</p>
      <div class="left-tab__actions">
        <AppButton size="lg" block data-autofocus @click="$emit('history')">Lihat riwayat</AppButton>
        <AppButton size="lg" variant="secondary" block @click="$emit('dashboard')">Kembali ke Dasbor</AppButton>
      </div>
    </div>
  </SheetDialog>
</template>

<style scoped>
.left-tab {
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: var(--space-8);
  text-align: center;
  color: var(--text-primary);
}

.left-tab__label {
  display: flex;
  align-items: center;
  gap: var(--space-4);
  color: var(--status-danger);
}

.left-tab__muted {
  color: var(--text-secondary);
}

.left-tab__actions {
  display: flex;
  flex-direction: column;
  gap: var(--space-12);
  width: 100%;
  margin-top: var(--space-16);
}
</style>
