// Logo FokusBareng di Landing dan Dasbor: memuat ulang halaman dan kembali ke atas.
// Gulir ke atas dulu supaya peramban tidak mengembalikan posisi gulir lama setelah dimuat ulang.
export function reloadFromTop(event) {
  event?.preventDefault()
  window.scrollTo(0, 0)
  window.location.reload()
}
