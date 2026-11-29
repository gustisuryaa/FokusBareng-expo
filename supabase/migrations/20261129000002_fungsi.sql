-- FokusBareng: fungsi server. Fungsi di schema public dipanggil klien lewat supabase.rpc(),
-- helper di schema privat tidak terbuka ke API. Wasit di sini adalah port dari src/domain/referee.js:
-- klien boleh menebak hasil lebih dulu, tetapi yang menulis hasil hanya server.
-- Galat memakai HINT berisi kode ERROR_CODES (src/services/errors.js).

-- Angka aturan main. HARUS sama dengan src/config/gameRules.js (dijaga tests/sqlRules.test.js).
create function privat.aturan(p_mode mode_room) returns jsonb
language sql immutable as $$
  select case when p_mode = 'demo' then
-- aturan-demo:mulai
'{"durationsMin":[3],"defaultDurationMin":3,"roomTtlMs":1800000,"responseWindowMs":20000,"firstAtMs":30000,"intervalMinMs":40000,"intervalMaxMs":60000,"quietEndMs":30000,"disconnectToleranceMs":10000,"staleMs":6000,"notesMaxLength":140,"awardsPoints":false,"points":{"win":0,"draw":0,"lose":0}}'
-- aturan-demo:selesai
  else
-- aturan-normal:mulai
'{"durationsMin":[15,25,45,60],"defaultDurationMin":25,"roomTtlMs":1800000,"responseWindowMs":20000,"firstAtMs":240000,"intervalMinMs":240000,"intervalMaxMs":480000,"quietEndMs":60000,"disconnectToleranceMs":10000,"staleMs":6000,"notesMaxLength":140,"awardsPoints":true,"points":{"win":30,"draw":15,"lose":5}}'
-- aturan-normal:selesai
  end::jsonb
$$;

create function privat.ms(p_waktu timestamptz) returns bigint
language sql immutable as $$ select floor(extract(epoch from p_waktu) * 1000)::bigint $$;

create function privat.gagal(p_kode text, p_pesan text) returns void
language plpgsql as $$
begin
  raise exception '%', p_pesan using hint = p_kode;
end $$;

create function privat.uid_wajib() returns uuid
language plpgsql stable as $$
begin
  if auth.uid() is null then
    perform privat.gagal('auth/not-signed-in', 'Kamu perlu masuk dulu.');
  end if;
  return auth.uid();
end $$;

-- Mengunci baris room (urutan tulis per room jadi berurutan) dan memastikan pemanggil peserta
create function privat.room_peserta(p_id varchar, p_uid uuid) returns room
language plpgsql as $$
declare
  r room;
begin
  select * into r from room where id_room = p_id for update;
  if not found then
    perform privat.gagal('not-found', 'Room tidak ditemukan.');
  end if;
  if not exists (select 1 from peserta_room where id_room = p_id and uid = p_uid) then
    perform privat.gagal('permission-denied', 'Kamu bukan peserta room ini.');
  end if;
  return r;
end $$;

create function privat.wajib_lobi(r room) returns void
language plpgsql as $$
begin
  if r.status <> 'menunggu' or now() > r.kedaluwarsa_pada then
    perform privat.gagal('permission-denied', 'Battle sudah dimulai atau room tidak berlaku.');
  end if;
end $$;

create function privat.wajib_host(r room, p_uid uuid) returns void
language plpgsql as $$
begin
  if r.uid_pembuat <> p_uid then
    perform privat.gagal('permission-denied', 'Hanya host yang bisa melakukan ini.');
  end if;
end $$;

create function privat.tamu(p_id varchar) returns uuid
language sql stable as $$
  select p.uid from peserta_room p join room r using (id_room)
  where p.id_room = p_id and p.uid <> r.uid_pembuat
$$;

create function privat.sentuh(p_id varchar) returns void
language sql as $$ update room set diubah_pada = now() where id_room = p_id $$;

-- Wasit

-- Kapan p_uid kalah menurut data saat ini (port findLoss). Mengembalikan null bila belum ada alasan.
create function privat.kekalahan(p_id varchar, p_uid uuid, p_aturan jsonb, p_now bigint)
returns jsonb
language plpgsql stable as $$
declare
  k kehadiran;
  lost_at bigint;
  disconnect_at bigint;
  jendela record;
  respons bigint;
  missed_at bigint;
  missed_idx int;
  batas bigint;
begin
  select * into k from kehadiran where id_room = p_id and uid = p_uid;
  if found and (not k.online or p_now - privat.ms(k.terakhir) > (p_aturan ->> 'staleMs')::bigint) then
    lost_at := privat.ms(k.terakhir);
    disconnect_at := lost_at + (p_aturan ->> 'disconnectToleranceMs')::bigint;
  end if;

  for jendela in
    select c.urutan - 1 as idx, privat.ms(c.waktu_jadwal) as buka
    from check_in c where c.id_room = p_id order by c.waktu_jadwal, c.urutan
  loop
    batas := jendela.buka + (p_aturan ->> 'responseWindowMs')::bigint;
    select privat.ms(waktu_respons) into respons from respons_check_in
    where id_room = p_id and uid = p_uid and urutan = jendela.idx + 1;
    if respons is not null and respons >= jendela.buka and respons <= batas then
      continue;
    end if;
    missed_idx := jendela.idx;
    if lost_at is not null and lost_at <= batas then
      missed_at := greatest(batas, disconnect_at);
    else
      missed_at := batas;
    end if;
    exit;
  end loop;

  if disconnect_at is null and missed_at is null then
    return null;
  end if;
  -- Yang paling awal menentukan; bila sama, putus didahulukan
  if disconnect_at is not null and (missed_at is null or disconnect_at <= missed_at) then
    return jsonb_build_object('at', disconnect_at, 'reason', 'disconnect',
      'index', case when missed_at = disconnect_at then missed_idx end);
  end if;
  return jsonb_build_object('at', missed_at, 'reason', 'missed_checkin', 'index', missed_idx);
end $$;

-- Keputusan wasit pada p_now (port evaluateBattle). Null bila battle masih berjalan.
create function privat.nilai_battle(p_id varchar, p_now bigint) returns jsonb
language plpgsql stable as $$
declare
  r room;
  a jsonb := privat.aturan((select mode from room where id_room = p_id));
  tamu uuid := privat.tamu(p_id);
  akhir bigint;
  batas bigint;
  kalah_host jsonb;
  kalah_tamu jsonb;
  putus jsonb[] := '{}';
  x jsonb;
  y jsonb;
  kalah jsonb;
  lain jsonb;
begin
  select * into r from room where id_room = p_id;
  if r.status <> 'berjalan' or tamu is null then
    return null;
  end if;
  akhir := privat.ms(r.waktu_mulai) + r.durasi_menit * 60000::bigint;
  batas := least(p_now, akhir);

  kalah_host := privat.kekalahan(p_id, r.uid_pembuat, a, p_now);
  if kalah_host is not null then
    kalah_host := kalah_host || jsonb_build_object('uid', r.uid_pembuat);
  end if;
  kalah_tamu := privat.kekalahan(p_id, tamu, a, p_now);
  if kalah_tamu is not null then
    kalah_tamu := kalah_tamu || jsonb_build_object('uid', tamu);
  end if;

  if kalah_host is not null and (kalah_host ->> 'at')::bigint <= batas then
    putus := putus || kalah_host;
  end if;
  if kalah_tamu is not null and (kalah_tamu ->> 'at')::bigint <= batas then
    putus := putus || kalah_tamu;
  end if;

  if cardinality(putus) = 0 then
    if p_now >= akhir then
      return jsonb_build_object('outcome', 'draw', 'reason', 'timeup');
    end if;
    return null;
  end if;

  if cardinality(putus) = 2 then
    x := putus[1];
    y := putus[2];
    if x ->> 'reason' = 'disconnect' and y ->> 'reason' = 'disconnect' then
      return jsonb_build_object('outcome', 'draw', 'reason', 'disconnect');
    end if;
    if x ->> 'index' is not null and x ->> 'index' = y ->> 'index' then
      return jsonb_build_object('outcome', 'draw', 'reason', 'missed_checkin', 'checkInIndex', (x ->> 'index')::int);
    end if;
    if (x ->> 'at')::bigint = (y ->> 'at')::bigint then
      return jsonb_strip_nulls(jsonb_build_object('outcome', 'draw', 'reason', x ->> 'reason',
        'checkInIndex', case when x ->> 'reason' = 'missed_checkin' then (x ->> 'index')::int end));
    end if;
    kalah := case when (x ->> 'at')::bigint < (y ->> 'at')::bigint then x else y end;
  else
    kalah := putus[1];
    lain := case when kalah ->> 'uid' = r.uid_pembuat::text then kalah_tamu else kalah_host end;
    -- Lawan juga belum menjawab Check-In yang sama dan masih punya waktu: tunggu, hasilnya bisa seri
    if kalah ->> 'index' is not null and lain is not null and lain ->> 'index' = kalah ->> 'index'
       and (lain ->> 'at')::bigint > batas then
      return null;
    end if;
  end if;

  return jsonb_strip_nulls(jsonb_build_object(
    'outcome', 'win',
    'reason', kalah ->> 'reason',
    'winnerUid', case when kalah ->> 'uid' = r.uid_pembuat::text then tamu else r.uid_pembuat end,
    'loserUid', (kalah ->> 'uid')::uuid,
    'checkInIndex', case when kalah ->> 'reason' = 'missed_checkin' then (kalah ->> 'index')::int end
  ));
end $$;

-- Menulis hasil, status, dan poin kedua peserta dalam satu transaksi
create function privat.tulis_hasil(p_id varchar, p_hasil jsonb) returns void
language plpgsql as $$
declare
  r room;
  a jsonb;
  poin jsonb;
begin
  select * into r from room where id_room = p_id;
  a := privat.aturan(r.mode);
  poin := a -> 'points';

  update room set
    status = 'selesai',
    waktu_selesai = now(),
    alasan_hasil = case p_hasil ->> 'reason'
      when 'forfeit' then 'keluar'
      when 'missed_checkin' then 'check_in_terlewat'
      when 'disconnect' then 'terputus'
      else 'waktu_habis' end::alasan_hasil,
    urutan_check_in_hasil = (p_hasil ->> 'checkInIndex')::int + 1,
    diubah_pada = now()
  where id_room = p_id;

  update peserta_room p set
    hasil = case
      when p_hasil ->> 'outcome' = 'draw' then 'seri'
      when p.uid::text = p_hasil ->> 'winnerUid' then 'menang'
      else 'kalah' end::hasil_peserta,
    poin_didapat = case
      when not (a ->> 'awardsPoints')::boolean then null
      when p_hasil ->> 'outcome' = 'draw' then (poin ->> 'draw')::int
      when p.uid::text = p_hasil ->> 'winnerUid' then (poin ->> 'win')::int
      else (poin ->> 'lose')::int end
  where p.id_room = p_id;
end $$;

-- Menilai dan menulis hasil bila wasit sudah memutuskan. true bila hasil baru saja ditulis.
create function privat.selesaikan(p_id varchar) returns boolean
language plpgsql as $$
declare
  keputusan jsonb;
begin
  perform 1 from room where id_room = p_id and status = 'berjalan' for update;
  if not found then
    return false;
  end if;
  keputusan := privat.nilai_battle(p_id, privat.ms(now()));
  if keputusan is null then
    return false;
  end if;
  perform privat.tulis_hasil(p_id, keputusan);
  return true;
end $$;

-- Jadwal Check-In (port generateCheckInSchedule), dalam ms sejak battle mulai
create function privat.jadwal_check_in(p_durasi int, a jsonb) returns bigint[]
language plpgsql volatile as $$
declare
  pertama bigint := (a ->> 'firstAtMs')::bigint;
  rentang bigint := (a ->> 'intervalMaxMs')::bigint - (a ->> 'intervalMinMs')::bigint;
  terakhir bigint := p_durasi * 60000::bigint - (a ->> 'quietEndMs')::bigint;
  offset_ms bigint;
  hasil bigint[] := '{}';
begin
  offset_ms := pertama + floor(random() * (rentang + 1))::bigint;
  while offset_ms <= terakhir loop
    hasil := hasil || offset_ms;
    offset_ms := offset_ms + (a ->> 'intervalMinMs')::bigint + floor(random() * (rentang + 1))::bigint;
  end loop;
  if cardinality(hasil) = 0 and pertama <= terakhir then
    hasil := array[pertama];
  end if;
  return hasil;
end $$;

-- Room dalam bentuk yang sama dengan struktur-data.md bagian 1, dilihat dari p_uid.
-- Bukan peserta hanya menerima meta dan guestUid (layar room penuh).
create function privat.bentuk_room(p_id varchar, p_uid uuid) returns jsonb
language plpgsql stable as $$
declare
  r room;
  tamu uuid := privat.tamu(p_id);
  meta jsonb;
  hasil_json jsonb := '{}'::jsonb;
  hasil_menang uuid;
  hasil_kalah uuid;
  semua jsonb;
begin
  select * into r from room where id_room = p_id;
  if not found then
    return null;
  end if;

  meta := jsonb_build_object(
    'hostUid', r.uid_pembuat,
    'durationMin', r.durasi_menit,
    'createdAt', privat.ms(r.dibuat_pada),
    'expiresAt', privat.ms(r.kedaluwarsa_pada)
  );
  if r.mode = 'demo' then
    meta := meta || '{"mode":"demo"}';
  end if;

  if not exists (select 1 from peserta_room where id_room = p_id and uid = p_uid) then
    return jsonb_strip_nulls(jsonb_build_object('meta', meta, 'guestUid', tamu));
  end if;

  if r.status = 'selesai' then
    select uid into hasil_menang from peserta_room where id_room = p_id and hasil = 'menang';
    select uid into hasil_kalah from peserta_room where id_room = p_id and hasil = 'kalah';
    hasil_json := jsonb_strip_nulls(jsonb_build_object(
      'outcome', case when hasil_menang is null then 'draw' else 'win' end,
      'reason', case r.alasan_hasil
        when 'keluar' then 'forfeit'
        when 'check_in_terlewat' then 'missed_checkin'
        when 'terputus' then 'disconnect'
        else 'timeup' end,
      'winnerUid', hasil_menang,
      'loserUid', hasil_kalah,
      'checkInIndex', r.urutan_check_in_hasil - 1,
      'at', privat.ms(r.waktu_selesai)
    ));
  end if;

  semua := jsonb_build_object(
    'meta', meta,
    'guestUid', tamu,
    'startRequested', r.mulai_diminta,
    'notesSet', (select jsonb_object_agg(uid, true) from notes_peserta where id_room = p_id),
    'ready', (select jsonb_object_agg(uid, true) from peserta_room where id_room = p_id and siap),
    'battle', case when r.waktu_mulai is null then null else jsonb_build_object(
      'startedAt', privat.ms(r.waktu_mulai),
      'checkIns', (select jsonb_object_agg(urutan - 1,
        jsonb_build_object('offsetMs', privat.ms(waktu_jadwal) - privat.ms(r.waktu_mulai)))
        from check_in where id_room = p_id)
    ) end,
    'responses', (select jsonb_object_agg(uid, jawaban) from (
      select uid, jsonb_object_agg(urutan - 1, privat.ms(waktu_respons)) as jawaban
      from respons_check_in where id_room = p_id group by uid) t),
    'presence', (select jsonb_object_agg(uid, jsonb_build_object('online', online, 'lastSeen', privat.ms(terakhir)))
      from kehadiran where id_room = p_id),
    'result', case when r.status = 'selesai' then hasil_json end,
    -- Notes sendiri selalu, Notes pemenang setelah hasil
    'notes', (select jsonb_object_agg(n.uid, n.isi) from notes_peserta n
      where n.id_room = p_id and (n.uid = p_uid or n.uid = hasil_menang))
  );
  return jsonb_strip_nulls(semua);
end $$;

-- API untuk klien

create function public.waktu_server() returns bigint
language sql stable as $$ select floor(extract(epoch from now()) * 1000)::bigint $$;

create function public.nama_pengguna(p_uid uuid) returns text
language plpgsql stable security definer set search_path = public as $$
declare
  hasil text;
begin
  perform privat.uid_wajib();
  select nama into hasil from pengguna where uid = p_uid;
  if hasil is null then
    perform privat.gagal('not-found', 'Profil tidak ditemukan.');
  end if;
  return hasil;
end $$;

-- Riwayat battle milik pemanggil dalam bentuk users/{uid}/history (struktur-data.md), room demo tidak dihitung
create function public.riwayat_saya() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  saya uuid := privat.uid_wajib();
begin
  return coalesce((
    select jsonb_object_agg(r.id_room, jsonb_build_object(
      'delta', p.poin_didapat,
      'outcome', case p.hasil when 'menang' then 'win' when 'kalah' then 'loss' else 'draw' end,
      'focusMin', floor(extract(epoch from
        least(r.waktu_selesai, r.waktu_mulai + make_interval(mins => r.durasi_menit)) - r.waktu_mulai) / 60)::int,
      'opponentName', coalesce(lawan.nama, 'Lawan'),
      'at', privat.ms(r.waktu_selesai)))
    from peserta_room p
    join room r using (id_room)
    left join peserta_room pl on pl.id_room = p.id_room and pl.uid <> p.uid
    left join pengguna lawan on lawan.uid = pl.uid
    where p.uid = saya and r.status = 'selesai' and r.mode = 'normal'
  ), '{}'::jsonb);
end $$;

create function public.buat_room(p_durasi int default null, p_mode mode_room default 'normal')
returns varchar
language plpgsql security definer set search_path = public as $$
declare
  saya uuid := privat.uid_wajib();
  a jsonb := privat.aturan(p_mode);
  durasi int := case when p_mode = 'demo' then (a ->> 'defaultDurationMin')::int
                     else coalesce(p_durasi, (a ->> 'defaultDurationMin')::int) end;
  id varchar(20) := substr(replace(gen_random_uuid()::text, '-', ''), 1, 20);
begin
  if not (a -> 'durationsMin') @> to_jsonb(durasi) then
    perform privat.gagal('invalid-argument', 'Durasi tidak tersedia.');
  end if;
  insert into room (id_room, uid_pembuat, mode, durasi_menit, kedaluwarsa_pada)
  values (id, saya, p_mode, durasi, now() + make_interval(secs => (a ->> 'roomTtlMs')::bigint / 1000));
  insert into peserta_room (id_room, uid) values (id, saya);
  return id;
end $$;

-- Tabel "membuka tautan room" (keputusan-aturan.md bagian 7, port resolveRoomEntry)
create function public.buka_room(p_id varchar) returns text
language plpgsql security definer set search_path = public as $$
declare
  saya uuid := privat.uid_wajib();
  r room;
  peserta boolean;
begin
  select * into r from room where id_room = p_id for update;
  if not found then
    return 'invalid';
  end if;
  perform privat.selesaikan(p_id);
  select * into r from room where id_room = p_id;
  peserta := exists (select 1 from peserta_room where id_room = p_id and uid = saya);

  if r.status = 'menunggu' and now() > r.kedaluwarsa_pada then
    return 'invalid';
  end if;
  if peserta then
    return case
      when r.status = 'selesai' then 'result'
      when r.status = 'berjalan' then 'arena'
      when r.uid_pembuat = saya then 'host_lobby'
      else 'guest_lobby' end;
  end if;
  if r.status = 'menunggu' and privat.tamu(p_id) is null then
    insert into peserta_room (id_room, uid) values (p_id, saya);
    perform privat.sentuh(p_id);
    return 'guest_lobby';
  end if;
  return 'full';
end $$;

create function public.ambil_room(p_id varchar) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  saya uuid := privat.uid_wajib();
begin
  -- Hasil yang sudah bisa diputus langsung ditulis, siapa pun yang membaca
  if exists (select 1 from peserta_room where id_room = p_id and uid = saya) then
    perform privat.selesaikan(p_id);
  end if;
  return privat.bentuk_room(p_id, saya);
end $$;

create function public.atur_durasi(p_id varchar, p_durasi int) returns void
language plpgsql security definer set search_path = public as $$
declare
  saya uuid := privat.uid_wajib();
  r room := privat.room_peserta(p_id, saya);
begin
  perform privat.wajib_host(r, saya);
  perform privat.wajib_lobi(r);
  if not (privat.aturan(r.mode) -> 'durationsMin') @> to_jsonb(p_durasi) then
    perform privat.gagal('invalid-argument', 'Durasi tidak tersedia.');
  end if;
  update room set durasi_menit = p_durasi, diubah_pada = now() where id_room = p_id;
end $$;

create function public.simpan_notes(p_id varchar, p_isi text) returns void
language plpgsql security definer set search_path = public as $$
declare
  saya uuid := privat.uid_wajib();
  r room := privat.room_peserta(p_id, saya);
  maks int := (privat.aturan(r.mode) ->> 'notesMaxLength')::int;
begin
  perform privat.wajib_lobi(r);
  if p_isi is null or char_length(btrim(p_isi)) < 1 or char_length(p_isi) > maks then
    perform privat.gagal('invalid-argument', format('Notes harus 1 sampai %s karakter.', maks));
  end if;
  insert into notes_peserta (id_room, uid, isi) values (p_id, saya, p_isi)
  on conflict (id_room, uid) do update set isi = excluded.isi;
  perform privat.sentuh(p_id);
end $$;

create function public.minta_mulai(p_id varchar) returns void
language plpgsql security definer set search_path = public as $$
declare
  saya uuid := privat.uid_wajib();
  r room := privat.room_peserta(p_id, saya);
begin
  perform privat.wajib_host(r, saya);
  perform privat.wajib_lobi(r);
  if privat.tamu(p_id) is null or (select count(*) from notes_peserta where id_room = p_id) < 2 then
    perform privat.gagal('permission-denied', 'Lawan dan Notes 2/2 dibutuhkan sebelum mulai.');
  end if;
  update room set mulai_diminta = true, diubah_pada = now() where id_room = p_id;
end $$;

create function public.batal_mulai(p_id varchar) returns void
language plpgsql security definer set search_path = public as $$
declare
  saya uuid := privat.uid_wajib();
  r room := privat.room_peserta(p_id, saya);
begin
  perform privat.wajib_lobi(r);
  update room set mulai_diminta = false, diubah_pada = now() where id_room = p_id;
  update peserta_room set siap = false where id_room = p_id;
end $$;

-- Battle mulai begitu kedua pemain siap. Aman dipanggil berulang.
create function privat.mulai_jika_siap(p_id varchar) returns void
language plpgsql as $$
declare
  r room;
  mulai timestamptz := now();
  jadwal bigint[];
  i int;
begin
  select * into r from room where id_room = p_id for update;
  if r.status <> 'menunggu' or not r.mulai_diminta or now() > r.kedaluwarsa_pada then
    return;
  end if;
  if (select count(*) from peserta_room where id_room = p_id and siap) < 2
     or (select count(*) from notes_peserta where id_room = p_id) < 2 then
    return;
  end if;
  jadwal := privat.jadwal_check_in(r.durasi_menit, privat.aturan(r.mode));
  update room set status = 'berjalan', waktu_mulai = mulai, diubah_pada = now() where id_room = p_id;
  for i in 1 .. cardinality(jadwal) loop
    insert into check_in (id_room, urutan, waktu_jadwal)
    values (p_id, i, mulai + make_interval(secs => jadwal[i] / 1000.0));
  end loop;
end $$;

create function public.konfirmasi_siap(p_id varchar) returns void
language plpgsql security definer set search_path = public as $$
declare
  saya uuid := privat.uid_wajib();
  r room := privat.room_peserta(p_id, saya);
begin
  perform privat.wajib_lobi(r);
  if not r.mulai_diminta then
    perform privat.gagal('permission-denied', 'Host belum menekan Mulai Adu Fokus.');
  end if;
  update peserta_room set siap = true where id_room = p_id and uid = saya;
  perform privat.sentuh(p_id);
  perform privat.mulai_jika_siap(p_id);
end $$;

create function public.mulai_battle(p_id varchar) returns void
language plpgsql security definer set search_path = public as $$
declare
  saya uuid := privat.uid_wajib();
  r room := privat.room_peserta(p_id, saya);
begin
  perform privat.wajib_host(r, saya);
  perform privat.mulai_jika_siap(p_id);
end $$;

create function public.detak_kehadiran(p_id varchar, p_online boolean) returns void
language plpgsql security definer set search_path = public as $$
declare
  saya uuid := privat.uid_wajib();
begin
  perform privat.room_peserta(p_id, saya);
  insert into kehadiran (id_room, uid, online, terakhir) values (p_id, saya, p_online, now())
  on conflict (id_room, uid) do update set online = excluded.online, terakhir = excluded.terakhir;
  perform privat.sentuh(p_id);
end $$;

create function public.jawab_check_in(p_id varchar, p_indeks int) returns void
language plpgsql security definer set search_path = public as $$
declare
  saya uuid := privat.uid_wajib();
  r room := privat.room_peserta(p_id, saya);
  buka timestamptz;
  jendela interval := make_interval(secs => (privat.aturan(r.mode) ->> 'responseWindowMs')::int / 1000.0);
begin
  select waktu_jadwal into buka from check_in where id_room = p_id and urutan = p_indeks + 1;
  if r.status <> 'berjalan' or buka is null or now() < buka or now() > buka + jendela
     or exists (select 1 from respons_check_in where id_room = p_id and urutan = p_indeks + 1 and uid = saya) then
    perform privat.gagal('permission-denied', 'Waktu menjawab Check-In sudah lewat.');
  end if;
  insert into respons_check_in (id_room, urutan, uid, waktu_respons) values (p_id, p_indeks + 1, saya, now());
  perform privat.sentuh(p_id);
end $$;

-- Keluar dari Arena: kalah. Bila wasit ternyata sudah memutus lebih dulu, hasil itu yang berlaku.
create function public.keluar_battle(p_id varchar) returns void
language plpgsql security definer set search_path = public as $$
declare
  saya uuid := privat.uid_wajib();
  r room := privat.room_peserta(p_id, saya);
begin
  if r.status = 'selesai' or privat.selesaikan(p_id) then
    perform privat.gagal('already-exists', 'Hasil battle sudah tercatat.');
  end if;
  if r.status <> 'berjalan' then
    perform privat.gagal('permission-denied', 'Battle tidak sedang berjalan.');
  end if;
  perform privat.tulis_hasil(p_id, jsonb_build_object(
    'outcome', 'win', 'reason', 'forfeit', 'winnerUid', privat.tamu_lawan(p_id, saya), 'loserUid', saya));
end $$;

create function privat.tamu_lawan(p_id varchar, p_uid uuid) returns uuid
language sql stable as $$ select uid from peserta_room where id_room = p_id and uid <> p_uid $$;

-- Klien meminta wasit menilai. Galat bila belum ada keputusan.
create function public.klaim_hasil(p_id varchar) returns void
language plpgsql security definer set search_path = public as $$
declare
  saya uuid := privat.uid_wajib();
  r room := privat.room_peserta(p_id, saya);
begin
  if r.status = 'selesai' then
    perform privat.gagal('already-exists', 'Hasil battle sudah tercatat.');
  end if;
  if not privat.selesaikan(p_id) then
    perform privat.gagal('permission-denied', 'Hasil belum memenuhi syarat.');
  end if;
end $$;

-- Poin pemanggil untuk room ini (ditulis server saat hasil). Null untuk room demo.
create function public.poin_room(p_id varchar) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  saya uuid := privat.uid_wajib();
begin
  if not exists (select 1 from room where id_room = p_id and status = 'selesai') then
    perform privat.gagal('permission-denied', 'Battle belum selesai.');
  end if;
  return (select riwayat_saya() -> p_id);
end $$;

create function public.simpan_sesi_mandiri(
  p_teknik text, p_menit int, p_mulai bigint, p_selesai bigint, p_penuh boolean
) returns varchar
language plpgsql security definer set search_path = public as $$
declare
  saya uuid := privat.uid_wajib();
  id varchar(20) := substr(replace(gen_random_uuid()::text, '-', ''), 1, 20);
  teknik teknik_belajar;
begin
  teknik := case p_teknik when 'pomodoro' then 'pomodoro' when 'long' then 'fokus_panjang'
                          when 'block' then 'satu_blok' end;
  -- Toleransi 5 detik untuk selisih jam perangkat
  if teknik is null or p_menit is null or p_menit < 1 or p_penuh is null
     or p_selesai < p_mulai or p_selesai > privat.ms(now()) + 5000
     or p_menit > (p_selesai - p_mulai) / 60000 then
    perform privat.gagal('invalid-argument', 'Data sesi tidak valid.');
  end if;
  insert into sesi_mandiri (id_sesi, uid, teknik, menit_fokus, waktu_mulai, waktu_selesai, selesai_penuh)
  values (id, saya, teknik, p_menit, to_timestamp(p_mulai / 1000.0), to_timestamp(p_selesai / 1000.0), p_penuh);
  return id;
end $$;

create function public.daftar_sesi_mandiri() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  saya uuid := privat.uid_wajib();
begin
  return coalesce((select jsonb_object_agg(id_sesi, jsonb_build_object(
      'technique', case teknik when 'fokus_panjang' then 'long' when 'satu_blok' then 'block' else 'pomodoro' end,
      'focusMin', menit_fokus,
      'startedAt', privat.ms(waktu_mulai),
      'endedAt', privat.ms(waktu_selesai),
      'completed', selesai_penuh))
    from sesi_mandiri where uid = saya), '{}'::jsonb);
end $$;

-- Hak akses: hanya pengguna yang masuk yang boleh memanggil API
revoke execute on all functions in schema public from public, anon;
revoke execute on all functions in schema privat from public, anon, authenticated;
grant execute on function privat.adalah_peserta(varchar) to authenticated;
grant execute on function
  public.waktu_server(), public.nama_pengguna(uuid), public.riwayat_saya(),
  public.buat_room(int, mode_room), public.buka_room(varchar), public.ambil_room(varchar),
  public.atur_durasi(varchar, int), public.simpan_notes(varchar, text), public.minta_mulai(varchar),
  public.batal_mulai(varchar), public.konfirmasi_siap(varchar), public.mulai_battle(varchar),
  public.detak_kehadiran(varchar, boolean), public.jawab_check_in(varchar, int),
  public.keluar_battle(varchar), public.klaim_hasil(varchar), public.poin_room(varchar),
  public.simpan_sesi_mandiri(text, int, bigint, bigint, boolean), public.daftar_sesi_mandiri()
to authenticated;
