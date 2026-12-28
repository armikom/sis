-- Staff looking at SIS as one of their students (read-only, one course). The state sits on the staff member's own
-- session row: the cookie does not change and no session is created for the student.
alter table user_session add column view_as_person_id bigint references person(id) on delete set null;
alter table user_session add column view_as_course_id bigint references course(id) on delete set null;
