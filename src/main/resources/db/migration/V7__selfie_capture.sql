-- Front-camera photo taken right before the check-in completes, so the staff can see who held the phone
-- (one student checking in a friend with a second phone).
alter table class_session   add column selfie_capture boolean not null default false;
alter table checkin_attempt add column selfie_path    varchar(255);
alter table attendance      add column selfie_path    varchar(255);
