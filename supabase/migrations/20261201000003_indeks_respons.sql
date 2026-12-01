-- Saran Performance Advisor: foreign key respons_check_in (id_room, uid) ke peserta_room belum berindeks
create index if not exists respons_check_in_id_room_uid_idx on respons_check_in (id_room, uid);
