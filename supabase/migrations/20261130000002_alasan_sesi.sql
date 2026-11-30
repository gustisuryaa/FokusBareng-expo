-- Alasan sesi Belajar Mandiri berakhir (diputuskan 30 Nov 2026), untuk status di riwayat:
-- selesai, manual (diakhiri sendiri), lewat_checkin, keluar_tab (tab ditinggal lebih dari 10 detik saat Fokus).
-- Sesi lama tidak mencatat alasan, jadi kolomnya boleh kosong; klien jatuh ke selesai_penuh.

alter table sesi_mandiri
  add column alasan_berakhir text
    constraint chk_sesi_alasan check (alasan_berakhir in ('selesai', 'manual', 'lewat_checkin', 'keluar_tab')),
  add constraint chk_sesi_alasan_penuh check (alasan_berakhir is null or (alasan_berakhir = 'selesai') = selesai_penuh),
  -- Check-In hanya bisa terlewat bila Check-In aktif
  add constraint chk_sesi_alasan_check_in check (alasan_berakhir is distinct from 'lewat_checkin' or check_in_aktif);

drop function public.simpan_sesi_mandiri(text, int, bigint, bigint, boolean, boolean);

create function public.simpan_sesi_mandiri(
  p_teknik text, p_menit int, p_mulai bigint, p_selesai bigint, p_penuh boolean, p_check_in boolean, p_alasan text
) returns varchar
language plpgsql security definer set search_path = public as $$
declare
  saya uuid := privat.uid_wajib();
  id varchar(20) := substr(replace(gen_random_uuid()::text, '-', ''), 1, 20);
  aturan jsonb := privat.aturan_solo();
  teknik teknik_belajar;
  poin int;
begin
  teknik := case p_teknik when 'pomodoro' then 'pomodoro' when 'long' then 'fokus_panjang'
                          when 'block' then 'satu_blok' end;
  -- Toleransi 5 detik untuk selisih jam perangkat
  if teknik is null or p_menit is null or p_menit < 1 or p_penuh is null or p_check_in is null
     or p_alasan is null or p_alasan not in ('selesai', 'manual', 'lewat_checkin', 'keluar_tab')
     or (p_alasan = 'selesai') <> p_penuh
     or (p_alasan = 'lewat_checkin' and not p_check_in)
     or p_menit > (aturan ->> 'maxFocusMin')::int
     or p_selesai < p_mulai or p_selesai > privat.ms(now()) + 5000
     or p_menit > (p_selesai - p_mulai) / 60000 then
    perform privat.gagal('invalid-argument', 'Data sesi tidak valid.');
  end if;
  -- Sesi tidak boleh dimulai sebelum akun dibuat, dan tidak boleh tumpang tindih dengan sesi lain
  if p_mulai < (select privat.ms(dibuat_pada) from pengguna where uid = saya) - 5000
     or exists (select 1 from sesi_mandiri
                where uid = saya
                  and privat.ms(waktu_mulai) < p_selesai and privat.ms(waktu_selesai) > p_mulai) then
    perform privat.gagal('invalid-argument', 'Data sesi tidak valid.');
  end if;
  poin := case when p_check_in then p_menit / (aturan ->> 'minutesPerPoint')::int else 0 end;
  insert into sesi_mandiri (id_sesi, uid, teknik, menit_fokus, waktu_mulai, waktu_selesai, selesai_penuh,
                            check_in_aktif, poin_didapat, alasan_berakhir)
  values (id, saya, teknik, p_menit, to_timestamp(p_mulai / 1000.0), to_timestamp(p_selesai / 1000.0), p_penuh,
          p_check_in, poin, p_alasan);
  return id;
end $$;

create or replace function public.daftar_sesi_mandiri() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  saya uuid := privat.uid_wajib();
begin
  return coalesce((select jsonb_object_agg(id_sesi, jsonb_build_object(
      'technique', case teknik when 'fokus_panjang' then 'long' when 'satu_blok' then 'block' else 'pomodoro' end,
      'focusMin', menit_fokus,
      'startedAt', privat.ms(waktu_mulai),
      'endedAt', privat.ms(waktu_selesai),
      'completed', selesai_penuh,
      'endReason', case alasan_berakhir when 'selesai' then 'completed' when 'manual' then 'manual'
                                        when 'lewat_checkin' then 'missed_checkin' when 'keluar_tab' then 'left_tab' end,
      'checkIn', check_in_aktif,
      'points', poin_didapat))
    from sesi_mandiri where uid = saya), '{}'::jsonb);
end $$;

revoke execute on function public.simpan_sesi_mandiri(text, int, bigint, bigint, boolean, boolean, text) from public, anon;
grant execute on function public.simpan_sesi_mandiri(text, int, bigint, bigint, boolean, boolean, text) to authenticated;
