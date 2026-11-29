# Back-end Supabase

Basis data PostgreSQL di Supabase. Penjelasan tabel dan fungsi ada di `docs/backend-supabase.md`.

| Berkas | Isi |
|---|---|
| `migrations/20261129000001_skema.sql` | Tabel, constraint, trigger, RLS, Realtime |
| `migrations/20261129000002_fungsi.sql` | Wasit dan fungsi API yang dipanggil aplikasi |
| `migrations/20261129000003_search_path.sql` | Perbaikan dari Security Advisor |
| `tests/uji-wasit.mjs` | Uji alur dan kesetaraan wasit SQL dengan `src/domain/referee.js` |

## Menerapkan ke project baru

Jalankan ketiga migrasi berurutan di Supabase Dashboard > SQL Editor. Lalu di Authentication > Sign In / Providers > Email, matikan **Confirm email** supaya akun langsung bisa dipakai setelah daftar.

## Uji wasit di PostgreSQL lokal

Butuh PostgreSQL 15 ke atas dan paket `pg` (tidak masuk `package.json`, pasang terpisah).

```bash
psql -U postgres -f supabase/tests/stub-supabase.sql
for f in supabase/migrations/*.sql; do psql -U postgres -d fbtest -v ON_ERROR_STOP=1 -f "$f"; done
DATABASE_URL=postgres://postgres:PASSWORD@127.0.0.1/fbtest node supabase/tests/uji-wasit.mjs
```

Uji terakhir (29 Nov 2026): 18 lolos, wasit SQL sama dengan `referee.js` di 2400 titik waktu acak.
