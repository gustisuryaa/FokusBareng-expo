-- Poin Belajar Mandiri (diputuskan 30 Nov 2026): 1 poin per 5 menit fokus, dibulatkan ke bawah,
-- hanya bila Check-In aktif. Poin ikut dijumlahkan ke gelar bersama poin room.

-- Angka aturan solo. HARUS sama dengan SOLO_RULES di src/config/gameRules.js (dijaga tests/sqlRules.test.js).
create function privat.aturan_solo() returns jsonb
language sql immutable set search_path = public as $$
-- aturan-solo:mulai
select '{"minutesPerPoint":5,"maxFocusMin":100}'::jsonb
-- aturan-solo:selesai
$$;

-- Sesi lama tidak berpoin dan tidak mencatat Check-In, jadi nilai awalnya false dan 0
alter table sesi_mandiri
  add column check_in_aktif boolean not null default false,
  add column poin_didapat   int     not null default 0 check (poin_didapat >= 0);

-- Poin selalu sama dengan rumus, apa pun yang dikirim klien
alter table sesi_mandiri add constraint chk_sesi_poin
  check (poin_didapat = case when check_in_aktif then menit_fokus / 5 else 0 end);

drop function public.simpan_sesi_mandiri(text, int, bigint, bigint, boolean);

create function public.simpan_sesi_mandiri(
  p_teknik text, p_menit int, p_mulai bigint, p_selesai bigint, p_penuh boolean, p_check_in boolean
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
                            check_in_aktif, poin_didapat)
  values (id, saya, teknik, p_menit, to_timestamp(p_mulai / 1000.0), to_timestamp(p_selesai / 1000.0), p_penuh,
          p_check_in, poin);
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
      'checkIn', check_in_aktif,
      'points', poin_didapat))
    from sesi_mandiri where uid = saya), '{}'::jsonb);
end $$;

alter function privat.aturan_solo() set search_path = public;
revoke execute on function public.simpan_sesi_mandiri(text, int, bigint, bigint, boolean, boolean) from public, anon;
grant execute on function public.simpan_sesi_mandiri(text, int, bigint, bigint, boolean, boolean) to authenticated;
revoke execute on function privat.aturan_solo() from public, anon, authenticated;
