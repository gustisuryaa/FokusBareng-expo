-- FokusBareng: skema PostgreSQL (Supabase). Turunan dari docs/erd/v2 (MySQL) dengan tiga tambahan:
-- notes_peserta (Notes dipisah supaya rahasia), kehadiran (presence), dan kolom lobi di room.
-- Semua penulisan lewat fungsi di 20261129000002_fungsi.sql; klien tidak punya izin INSERT/UPDATE langsung.

create schema if not exists privat;

create type mode_room as enum ('normal', 'demo');
create type status_room as enum ('menunggu', 'berjalan', 'selesai');
create type alasan_hasil as enum ('keluar', 'check_in_terlewat', 'terputus', 'waktu_habis');
create type hasil_peserta as enum ('menang', 'kalah', 'seri');
create type teknik_belajar as enum ('pomodoro', 'fokus_panjang', 'satu_blok');

create table tier (
  id_tier      int generated always as identity primary key,
  nama_tier    varchar(20) not null unique,
  poin_minimum int not null unique check (poin_minimum >= 0)
);

-- Satu baris per akun Supabase Auth, dibuat trigger saat daftar
create table pengguna (
  uid         uuid primary key references auth.users (id) on delete cascade,
  nama        varchar(60) not null check (char_length(btrim(nama)) between 1 and 60),
  email       varchar(100) not null unique,
  dibuat_pada timestamptz not null default now()
);

create table room (
  id_room               varchar(20) primary key,
  uid_pembuat           uuid not null references pengguna (uid) on delete restrict,
  mode                  mode_room not null default 'normal',
  durasi_menit          int not null default 25,
  status                status_room not null default 'menunggu',
  mulai_diminta         boolean not null default false,
  dibuat_pada           timestamptz not null default now(),
  kedaluwarsa_pada      timestamptz not null,
  waktu_mulai           timestamptz,
  waktu_selesai         timestamptz,
  alasan_hasil          alasan_hasil,
  urutan_check_in_hasil int,
  diubah_pada           timestamptz not null default now(),  -- disentuh setiap perubahan, memicu Realtime
  constraint chk_room_durasi check (
    (mode = 'normal' and durasi_menit in (15, 25, 45, 60)) or (mode = 'demo' and durasi_menit = 3)
  ),
  constraint chk_room_waktu check (waktu_selesai is null or waktu_selesai >= waktu_mulai),
  constraint chk_room_alasan check ((status = 'selesai') = (alasan_hasil is not null)),
  constraint chk_room_mulai check (status = 'menunggu' or waktu_mulai is not null)
);

create table peserta_room (
  id_room      varchar(20) not null references room (id_room) on delete cascade,
  uid          uuid not null references pengguna (uid) on delete restrict,
  siap         boolean not null default false,
  hasil        hasil_peserta,
  poin_didapat int check (poin_didapat is null or poin_didapat >= 0),
  bergabung_pada timestamptz not null default now(),
  primary key (id_room, uid)
);

-- Notes dipisah dari peserta_room: lawan boleh melihat baris peserta (siap, hasil),
-- tetapi isi Notes hanya terbaca pemiliknya, atau lawan setelah pemiliknya menang.
create table notes_peserta (
  id_room varchar(20) not null,
  uid     uuid not null,
  isi     varchar(140) not null check (char_length(btrim(isi)) >= 1),
  primary key (id_room, uid),
  foreign key (id_room, uid) references peserta_room (id_room, uid) on delete cascade
);

create table check_in (
  id_room      varchar(20) not null references room (id_room) on delete cascade,
  urutan       int not null check (urutan >= 1),
  waktu_jadwal timestamptz not null,
  primary key (id_room, urutan)
);

create table respons_check_in (
  id_room       varchar(20) not null,
  urutan        int not null,
  uid           uuid not null,
  waktu_respons timestamptz not null,
  primary key (id_room, urutan, uid),
  foreign key (id_room, urutan) references check_in (id_room, urutan) on delete cascade,
  foreign key (id_room, uid) references peserta_room (id_room, uid) on delete cascade
);

-- Detak kehadiran. Pemain dianggap terputus bila online = false atau detak terakhir sudah basi.
create table kehadiran (
  id_room  varchar(20) not null,
  uid      uuid not null,
  online   boolean not null,
  terakhir timestamptz not null,
  primary key (id_room, uid),
  foreign key (id_room, uid) references peserta_room (id_room, uid) on delete cascade
);

create table sesi_mandiri (
  id_sesi       varchar(20) primary key,
  uid           uuid not null references pengguna (uid) on delete cascade,
  teknik        teknik_belajar not null,
  menit_fokus   int not null check (menit_fokus >= 1),
  waktu_mulai   timestamptz not null,
  waktu_selesai timestamptz not null,
  selesai_penuh boolean not null,
  constraint chk_sesi_waktu check (waktu_selesai >= waktu_mulai),
  constraint chk_sesi_lama check (menit_fokus * 60 <= extract(epoch from waktu_selesai - waktu_mulai))
);

create index on room (uid_pembuat);
create index on peserta_room (uid);
create index on sesi_mandiri (uid);

-- Batas dua peserta per room
create function privat.peserta_maks_dua() returns trigger
language plpgsql as $$
begin
  if (select count(*) from peserta_room where id_room = new.id_room) >= 2 then
    raise exception 'Room sudah berisi dua peserta' using hint = 'permission-denied';
  end if;
  return new;
end $$;

create trigger trg_peserta_maks_dua before insert on peserta_room
for each row execute function privat.peserta_maks_dua();

-- Profil dibuat dari nama yang dikirim saat daftar
create function privat.buat_pengguna() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into pengguna (uid, nama, email)
  values (new.id, left(btrim(coalesce(new.raw_user_meta_data ->> 'name', '')), 60), new.email);
  return new;
end $$;

create trigger trg_buat_pengguna after insert on auth.users
for each row execute function privat.buat_pengguna();

insert into tier (nama_tier, poin_minimum) values
  ('Teralihkan', 0), ('Terjaga', 90), ('Teguh', 240), ('Tajam', 480), ('Jawara', 900);

-- Keamanan: RLS aktif di semua tabel. Satu-satunya akses baca langsung adalah room milik peserta
-- (dibutuhkan Realtime) dan tabel tier. Selebihnya lewat fungsi.
alter table tier enable row level security;
alter table pengguna enable row level security;
alter table room enable row level security;
alter table peserta_room enable row level security;
alter table notes_peserta enable row level security;
alter table check_in enable row level security;
alter table respons_check_in enable row level security;
alter table kehadiran enable row level security;
alter table sesi_mandiri enable row level security;

create function privat.adalah_peserta(p_id_room varchar) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from peserta_room where id_room = p_id_room and uid = auth.uid())
$$;

grant usage on schema privat to authenticated;
grant execute on function privat.adalah_peserta(varchar) to authenticated;

-- Supabase memberi hak tabel bawaan ke anon dan authenticated; dicabut, lalu hanya SELECT yang perlu
revoke all on all tables in schema public from anon, authenticated;
grant select on room, tier to authenticated;

create policy tier_dibaca_semua on tier for select to authenticated using (true);
create policy room_dibaca_peserta on room for select to authenticated using (privat.adalah_peserta(id_room));

alter publication supabase_realtime add table room;
