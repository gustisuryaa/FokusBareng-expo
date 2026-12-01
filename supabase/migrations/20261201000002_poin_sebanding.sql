-- Anti farming poin duel (diputuskan 1 Des 2026, opsi C). Cermin calcBattlePoints di src/domain/referee.js:
-- battle yang berakhir sebelum Check-In pertama dibuka tidak berpoin; selebihnya poin penuh
-- dikali menit berjalan dibagi durasi, dibulatkan ke bawah.

create or replace function privat.tulis_hasil(p_id varchar, p_hasil jsonb) returns void
language plpgsql set search_path = public as $$
declare
  r room;
  a jsonb;
  poin jsonb;
  selesai timestamptz := now();
  menit int;
  berpoin boolean;
begin
  select * into r from room where id_room = p_id;
  a := privat.aturan(r.mode);
  poin := a -> 'points';
  -- Sama dengan focusMin di riwayat_saya: dibatasi sampai akhir timer
  menit := floor(extract(epoch from
    least(selesai, r.waktu_mulai + make_interval(mins => r.durasi_menit)) - r.waktu_mulai) / 60)::int;
  berpoin := (a ->> 'awardsPoints')::boolean
    and selesai >= (select min(waktu_jadwal) from check_in where id_room = p_id);

  update room set
    status = 'selesai',
    waktu_selesai = selesai,
    alasan_hasil = case p_hasil ->> 'reason'
      when 'forfeit' then 'keluar'
      when 'missed_checkin' then 'check_in_terlewat'
      when 'disconnect' then 'terputus'
      else 'waktu_habis' end::alasan_hasil,
    urutan_check_in_hasil = (p_hasil ->> 'checkInIndex')::int + 1,
    diubah_pada = selesai
  where id_room = p_id;

  update peserta_room p set
    hasil = case
      when p_hasil ->> 'outcome' = 'draw' then 'seri'
      when p.uid::text = p_hasil ->> 'winnerUid' then 'menang'
      else 'kalah' end::hasil_peserta,
    poin_didapat = case
      when not (a ->> 'awardsPoints')::boolean then null
      when not coalesce(berpoin, false) then 0
      else (case
        when p_hasil ->> 'outcome' = 'draw' then (poin ->> 'draw')::int
        when p.uid::text = p_hasil ->> 'winnerUid' then (poin ->> 'win')::int
        else (poin ->> 'lose')::int end) * menit / r.durasi_menit
      end
  where p.id_room = p_id;
end $$;

revoke execute on function privat.tulis_hasil(varchar, jsonb) from public, anon, authenticated;
