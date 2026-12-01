-- Waktu mulai sesi Belajar Mandiri dicatat server (audit 1 Des 2026). Sebelumnya klien mengirim
-- waktu mulai sendiri, jadi sesi palsu bisa dimundurkan ke masa lalu untuk mengumpulkan poin.

-- Satu sesi berjalan per pengguna: memulai sesi baru membatalkan yang lama, supaya sesi tidak bisa paralel
create table sesi_mandiri_berjalan (
  uid            uuid primary key references pengguna (uid) on delete cascade,
  id_sesi        varchar(20) not null unique,
  teknik         teknik_belajar not null,
  check_in_aktif boolean not null,
  waktu_mulai    timestamptz not null
);

alter table sesi_mandiri_berjalan enable row level security;
revoke all on sesi_mandiri_berjalan from anon, authenticated;

create function public.mulai_sesi_mandiri(p_teknik text, p_check_in boolean) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  saya uuid := privat.uid_wajib();
  id varchar(20) := substr(replace(gen_random_uuid()::text, '-', ''), 1, 20);
  teknik teknik_belajar;
  -- Dipotong ke milidetik supaya sama persis dengan startedAt yang diterima klien
  mulai timestamptz := date_trunc('milliseconds', now());
begin
  teknik := case p_teknik when 'pomodoro' then 'pomodoro' when 'long' then 'fokus_panjang'
                          when 'block' then 'satu_blok' end;
  if teknik is null or p_check_in is null then
    perform privat.gagal('invalid-argument', 'Data sesi tidak valid.');
  end if;
  insert into sesi_mandiri_berjalan (uid, id_sesi, teknik, check_in_aktif, waktu_mulai)
  values (saya, id, teknik, p_check_in, mulai)
  on conflict (uid) do update set id_sesi = excluded.id_sesi, teknik = excluded.teknik,
    check_in_aktif = excluded.check_in_aktif, waktu_mulai = excluded.waktu_mulai;
  return jsonb_build_object('id', id, 'startedAt', privat.ms(mulai));
end $$;

drop function public.simpan_sesi_mandiri(text, int, bigint, bigint, boolean, boolean, text);

-- Teknik, Check-In, dan waktu mulai diambil dari sesi berjalan, bukan dari klien.
-- Waktu selesai tetap dari klien (sesi bisa disimpan ulang setelah gagal), tetapi dibatasi waktu server.
create function public.simpan_sesi_mandiri(
  p_id varchar, p_menit int, p_selesai bigint, p_penuh boolean, p_alasan text
) returns varchar
language plpgsql security definer set search_path = public as $$
declare
  saya uuid := privat.uid_wajib();
  aturan jsonb := privat.aturan_solo();
  s sesi_mandiri_berjalan;
  mulai bigint;
  poin int;
begin
  -- Simpan ulang sesi yang sudah masuk tidak dihitung dua kali
  if exists (select 1 from sesi_mandiri where id_sesi = p_id and uid = saya) then
    return p_id;
  end if;
  select * into s from sesi_mandiri_berjalan where uid = saya and id_sesi = p_id for update;
  if not found then
    perform privat.gagal('invalid-argument', 'Sesi tidak ditemukan atau sudah diganti sesi baru.');
  end if;
  mulai := privat.ms(s.waktu_mulai);

  -- Toleransi 5 detik untuk selisih jam perangkat
  if p_menit is null or p_menit < 1 or p_penuh is null
     or p_alasan is null or p_alasan not in ('selesai', 'manual', 'lewat_checkin', 'keluar_tab')
     or (p_alasan = 'selesai') <> p_penuh
     or (p_alasan = 'lewat_checkin' and not s.check_in_aktif)
     or p_menit > (aturan ->> 'maxFocusMin')::int
     or p_selesai is null or p_selesai < mulai or p_selesai > privat.ms(now()) + 5000
     or p_menit > (p_selesai - mulai) / 60000 then
    perform privat.gagal('invalid-argument', 'Data sesi tidak valid.');
  end if;
  poin := case when s.check_in_aktif then p_menit / (aturan ->> 'minutesPerPoint')::int else 0 end;
  insert into sesi_mandiri (id_sesi, uid, teknik, menit_fokus, waktu_mulai, waktu_selesai, selesai_penuh,
                            check_in_aktif, poin_didapat, alasan_berakhir)
  values (p_id, saya, s.teknik, p_menit, s.waktu_mulai, to_timestamp(p_selesai / 1000.0), p_penuh,
          s.check_in_aktif, poin, p_alasan);
  delete from sesi_mandiri_berjalan where uid = saya;
  return p_id;
end $$;

revoke execute on function public.mulai_sesi_mandiri(text, boolean) from public, anon;
revoke execute on function public.simpan_sesi_mandiri(varchar, int, bigint, boolean, text) from public, anon;
grant execute on function public.mulai_sesi_mandiri(text, boolean) to authenticated;
grant execute on function public.simpan_sesi_mandiri(varchar, int, bigint, boolean, text) to authenticated;
