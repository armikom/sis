package com.armikom.sis.exam;

import com.armikom.sis.common.ApiException;
import com.armikom.sis.common.ErrorCode;
import com.armikom.sis.core.auth.CourseAccess;
import com.armikom.sis.core.course.EnrollmentRepository;
import com.armikom.sis.core.course.RosterStudent;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.sql.Timestamp;
import java.time.Clock;
import java.time.Instant;
import java.util.List;
import java.util.Map;

/**
 * Staff notes of a course ("course memory"): findings from analyses that should be kept for planning, optionally
 * tied to a topic label (as used on exam questions), a student and/or an exam. Staff only; never shown to students.
 */
@Service
public class CourseNoteService {

    public static final int MAX_BODY = 5000;
    public static final int MAX_TOPIC = 120;

    /** {@code studentNo}/{@code fullName}: the student the note is about (null = whole class). */
    public record CourseNoteDto(long id, long courseId, String topic, String studentNo, String fullName, Long examId,
                                String examTitle, String body, String authorName, String createdAt,
                                String updatedAt) {}

    /** Create or replace: blank topic / studentNo / null examId = not tied to one. */
    public record CourseNoteRequest(String body, String topic, String studentNo, Long examId) {}

    private static final String SELECT = """
            select n.id, n.course_id, n.topic, p.student_no, p.full_name, n.exam_id, e.title as exam_title, n.body,
                   a.full_name as author_name, n.created_at, n.updated_at
              from course_note n
              left join person p on p.id = n.person_id
              left join exam e on e.id = n.exam_id
              left join person a on a.id = n.author_id
            """;

    private final JdbcClient db;
    private final CourseAccess access;
    private final EnrollmentRepository enrollmentRepo;
    private final Clock clock;

    public CourseNoteService(JdbcClient db, CourseAccess access, EnrollmentRepository enrollmentRepo, Clock clock) {
        this.db = db;
        this.access = access;
        this.enrollmentRepo = enrollmentRepo;
        this.clock = clock;
    }

    /** Notes of the course, newest first; each filter is optional (studentNo, exact topic, examId). */
    @Transactional(readOnly = true)
    public List<CourseNoteDto> list(long courseId, String studentNo, String topic, Long examId) {
        access.requireStaff(courseId);
        StringBuilder sql = new StringBuilder(SELECT).append(" where n.course_id = :c");
        if (blank(studentNo) == null) studentNo = null;
        if (studentNo != null) sql.append(" and p.student_no = :s");
        if (blank(topic) != null) sql.append(" and n.topic = :t");
        if (examId != null) sql.append(" and n.exam_id = :e");
        sql.append(" order by n.created_at desc, n.id desc");
        JdbcClient.StatementSpec spec = db.sql(sql.toString()).param("c", courseId);
        if (studentNo != null) spec = spec.param("s", studentNo.trim());
        if (blank(topic) != null) spec = spec.param("t", topic.trim());
        if (examId != null) spec = spec.param("e", examId);
        return spec.query(CourseNoteService::map).list();
    }

    @Transactional
    public CourseNoteDto create(long courseId, CourseNoteRequest req) {
        access.requireStaff(courseId);
        Valid v = validate(courseId, req);
        Instant now = clock.instant();
        Long id = db.sql("""
                        insert into course_note (course_id, topic, person_id, exam_id, body, author_id, created_at, updated_at)
                        values (:c, :t, :p, :e, :b, :a, :now, :now) returning id""")
                .param("c", courseId).param("t", v.topic).param("p", v.personId).param("e", v.examId)
                .param("b", v.body).param("a", access.currentPerson().personId())
                .param("now", Timestamp.from(now))
                .query(Long.class).single();
        return get(id);
    }

    @Transactional
    public CourseNoteDto update(long id, CourseNoteRequest req) {
        long courseId = courseOf(id);
        access.requireStaff(courseId);
        Valid v = validate(courseId, req);
        db.sql("update course_note set topic = :t, person_id = :p, exam_id = :e, body = :b, updated_at = :now where id = :id")
                .param("t", v.topic).param("p", v.personId).param("e", v.examId).param("b", v.body)
                .param("now", Timestamp.from(clock.instant())).param("id", id).update();
        return get(id);
    }

    @Transactional
    public void delete(long id) {
        long courseId = courseOf(id);
        access.requireStaff(courseId);
        db.sql("delete from course_note where id = :id").param("id", id).update();
    }

    /** The course of a note; 404 when it does not exist. */
    public long courseOf(long id) {
        return db.sql("select course_id from course_note where id = :id").param("id", id).query(Long.class)
                .optional().orElseThrow(() -> new ApiException(ErrorCode.NOT_FOUND));
    }

    private CourseNoteDto get(long id) {
        return db.sql(SELECT + " where n.id = :id").param("id", id).query(CourseNoteService::map).single();
    }

    private record Valid(String body, String topic, Long personId, Long examId) {}

    private Valid validate(long courseId, CourseNoteRequest req) {
        if (req == null) throw new ApiException(ErrorCode.VALIDATION_ERROR);
        String body = blank(req.body());
        if (body == null) throw new ApiException(ErrorCode.VALIDATION_ERROR, Map.of("body", "Not boş olamaz"));
        if (body.length() > MAX_BODY) {
            throw new ApiException(ErrorCode.VALIDATION_ERROR, Map.of("body", "En fazla " + MAX_BODY + " karakter"));
        }
        String topic = blank(req.topic());
        if (topic != null && topic.length() > MAX_TOPIC) {
            throw new ApiException(ErrorCode.VALIDATION_ERROR, Map.of("topic", "En fazla " + MAX_TOPIC + " karakter"));
        }
        Long personId = null;
        String no = blank(req.studentNo());
        if (no != null) {
            personId = enrollmentRepo.rosterStudent(courseId, no).map(RosterStudent::personId)
                    .orElseThrow(() -> new ApiException(ErrorCode.NOT_IN_ROSTER));
        }
        if (req.examId() != null) {
            Long examCourse = db.sql("select course_id from exam where id = :id").param("id", req.examId())
                    .query(Long.class).optional().orElse(null);
            if (examCourse == null || examCourse != courseId) {
                throw new ApiException(ErrorCode.VALIDATION_ERROR, Map.of("examId", "Sınav bu derse ait değil"));
            }
        }
        return new Valid(body, topic, personId, req.examId());
    }

    private static String blank(String s) {
        if (s == null) return null;
        String t = s.trim();
        return t.isEmpty() ? null : t;
    }

    private static CourseNoteDto map(java.sql.ResultSet rs, int row) throws java.sql.SQLException {
        long examId = rs.getLong("exam_id");
        Long exam = rs.wasNull() ? null : examId;
        return new CourseNoteDto(rs.getLong("id"), rs.getLong("course_id"), rs.getString("topic"),
                rs.getString("student_no"), rs.getString("full_name"), exam, rs.getString("exam_title"),
                rs.getString("body"), rs.getString("author_name"),
                rs.getTimestamp("created_at").toInstant().toString(),
                rs.getTimestamp("updated_at").toInstant().toString());
    }
}
