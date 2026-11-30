<script setup>
// Logo FokusBareng "Cincin Fokus Berpasangan" (src/assets/brand/redesign).
// Tinggi mengikuti font-size kelas tipografi di elemen ini, misalnya title-20 atau heading-24.
</script>

<template>
  <span class="brand-logo">
    <svg class="brand-logo__mark" viewBox="0 0 100 100" fill="none" aria-hidden="true" focusable="false">
      <path d="M 46.50 94.86 A 45 45 0 0 1 46.50 5.14 L 46.50 15.18 A 35 35 0 0 0 46.50 84.82 Z" class="brand-logo__accent" />
      <rect x="39.5" y="73.0" width="7.0" height="15.5" class="brand-logo__accent" />
      <path d="M 53.50 5.14 A 45 45 0 0 1 53.50 94.86 L 53.50 84.82 A 35 35 0 0 0 53.50 15.18 Z" fill="currentColor" />
      <rect x="53.5" y="11.5" width="7.0" height="15.5" fill="currentColor" />
      <path d="M 23 50 A 27 27 0 0 1 77 50 L 67 50 A 17 17 0 0 0 33 50 Z" class="brand-logo__accent" />
      <path d="M 77 50 A 27 27 0 0 1 23 50 L 33 50 A 17 17 0 0 0 67 50 Z" fill="currentColor" />
      <circle cx="50" cy="50" r="8.5" class="brand-logo__accent" />
    </svg>
    <span class="brand-logo__text">FokusBareng</span>
  </span>
</template>

<style scoped>
.brand-logo {
  display: inline-flex;
  align-items: center;
  gap: 0.4em;
  flex-shrink: 0;
  vertical-align: middle;
  color: var(--text-primary);
  line-height: 1;
}

.brand-logo__mark {
  width: 1.25em;
  height: 1.25em;
  flex-shrink: 0;
}

.brand-logo__accent {
  fill: var(--accent-amber);
}

.brand-logo__text {
  font-weight: 700;
  letter-spacing: -0.025em;
  white-space: nowrap;
}
</style>
