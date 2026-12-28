-- Merging attendance sessions: the same lecture was sometimes opened twice. A merge creates a new session with copies
-- of the best record of each student; the originals keep all their rows and are only hidden (merged_into_id).
alter table class_session add column merged_into_id bigint references class_session(id);
create index ix_session_merged_into on class_session(merged_into_id) where merged_into_id is not null;

-- Set on the copies in a merged session: the session the record was made in (its frame and selfie belong to that one).
alter table attendance add column merged_from_session_id bigint references class_session(id);

-- One phone, one student still holds for check-ins; copies may repeat a device (two students, one phone, two sessions)
-- and are flagged DEVICE_SHARED instead. The name stays: CheckinService reads it from the violation message.
alter table attendance drop constraint uq_att_device;
create unique index uq_att_device on attendance(session_id, device_id) where merged_from_session_id is null;
