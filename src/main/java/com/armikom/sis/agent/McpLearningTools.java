package com.armikom.sis.agent;

import com.armikom.sis.common.ApiException;
import com.armikom.sis.common.ErrorCode;
import com.armikom.sis.exam.CourseNoteService;
import com.armikom.sis.exam.CourseNoteService.CourseNoteRequest;
import com.armikom.sis.exam.ExamAnalysisService;
import com.armikom.sis.exam.TransferService;
import com.armikom.sis.exam.TransferService.PairRequest;
import com.armikom.sis.exam.TransferService.PairsRequest;
import org.springframework.core.annotation.Order;
import org.springframework.stereotype.Component;
import tools.jackson.databind.JsonNode;

import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.function.Supplier;

import static com.armikom.sis.agent.McpTool.integer;
import static com.armikom.sis.agent.McpTool.listOf;
import static com.armikom.sis.agent.McpTool.obj;
import static com.armikom.sis.agent.McpTool.schema;
import static com.armikom.sis.agent.McpTool.str;

/**
 * Staff tools for the course memory: learning reports across exams, course notes (findings kept for planning) and
 * the transfer analysis of an exam whose questions are paired with earlier ones. Deleting a note is left to the site.
 */
@Component
@Order(5)
public class McpLearningTools implements McpToolProvider {

    private static final String COURSE_OF_NOTE = "select course_id from course_note where id = :id";

    private final ExamAnalysisService analysis;
    private final CourseNoteService notes;
    private final TransferService transfer;

    public McpLearningTools(ExamAnalysisService analysis, CourseNoteService notes, TransferService transfer) {
        this.analysis = analysis;
        this.notes = notes;
        this.transfer = transfer;
    }

    @Override
    public List<McpTool> tools() {
        McpTool.Audience t = McpTool.Audience.INSTRUCTOR;
        Map<String, Object> pair = obj("The pair of one question of this exam.",
                "question_id!", integer("Question of this exam (see get_exam)."),
                "paired_question_id", integer("Question of an earlier exam of the course it is the isomorphic "
                        + "version of; omit or null to remove the pair."),
                "recognition_choice", str("Wrong option of this question whose content repeats the earlier "
                        + "question's answer (a recognition trap), e.g. 'C'; omit for none."));
        return List.of(
                McpTool.read(t, "course_learning", "Learning report of the course",
                        "Across all exams of the course: success rate per topic label with weak students, and per "
                                + "student exam count, percent and weak topics. Rates are point-weighted.",
                        schema(), c -> {
                            long courseId = c.courseId();
                            return api(() -> analysis.course(courseId));
                        }),
                McpTool.read(t, "student_learning", "Learning report of one student",
                        "One student's exams, success per topic and the questions they missed (answer and key). "
                                + "Read the course notes of the student too (list_course_notes with student_no).",
                        schema("student_no!", str("Student number.")), c -> {
                            long courseId = c.courseId();
                            String no = c.args().str("student_no");
                            return api(() -> analysis.student(courseId, no));
                        }),
                McpTool.read(t, "list_course_notes", "Course notes",
                        "The staff's notes of the course (course memory): findings from earlier analyses, tied to "
                                + "a topic label, a student and/or an exam; newest first. Read them before planning "
                                + "or analysing, so earlier findings are not lost. Students never see these notes.",
                        schema("student_no", str("Only notes about this student (optional)."),
                                "topic", str("Only notes with exactly this topic label (optional)."),
                                "exam_id", integer("Only notes about this exam (optional).")), c -> {
                            long courseId = c.courseId();
                            var a = c.args();
                            return api(() -> notes.list(courseId, a.optStr("student_no"), a.optStr("topic"),
                                    a.optNum("exam_id")));
                        }),
                McpTool.write(t, "add_course_note", "Add a course note",
                        "Saves a finding in the course memory, e.g. 'Transfer quiz: RIPR did not transfer (94% → "
                                + "33%); write isomorphic pool variants'. Tie it to a topic label (as on the exam "
                                + "questions), a student (roster number) and/or an exam when it is about one. Keep "
                                + "it short and factual. Ask the staff member first.",
                        schema("body!", str("The note (at most 5000 characters)."),
                                "topic", str("Topic label, as used on exam questions (optional)."),
                                "student_no", str("Roster number of the student it is about (optional)."),
                                "exam_id", integer("Exam it is about (optional).")), c -> {
                            long courseId = c.courseId();
                            CourseNoteRequest req = noteRequest(c.args());
                            return api(() -> notes.create(courseId, req));
                        }),
                McpTool.write(t, "update_course_note", "Change a course note",
                        "Replaces a note: body, topic, student_no and exam_id are all set from this call (an omitted "
                                + "topic/student/exam unties it). Ask the staff member first.",
                        schema("note_id!", integer("Note id (see list_course_notes)."),
                                "body!", str("The note (at most 5000 characters)."),
                                "topic", str("Topic label (optional)."),
                                "student_no", str("Roster number of the student (optional)."),
                                "exam_id", integer("Exam id (optional).")), c -> {
                            long id = c.args().num("note_id");
                            c.courseOf(COURSE_OF_NOTE, id, "Note not found.");
                            CourseNoteRequest req = noteRequest(c.args());
                            return api(() -> notes.update(id, req));
                        }),
                McpTool.read(t, "transfer_analysis", "Transfer analysis of an exam",
                        "For an exam whose questions are paired with earlier exam questions (same concept, new "
                                + "scenario): per question the success next to its pair on the same students and "
                                + "the drop (flagged above 15 points), the share choosing the recognition option "
                                + "(flagged above 10%), choice counts; per student this exam, the earlier exams, "
                                + "recognition options chosen and a flag (≥90% before and <50% now, or 3+ "
                                + "recognition options); the class band TRANSFER ≥85%, PARTIAL 70-85%, RECOGNITION "
                                + "<70%; and the earlier exams' questions to pair with.",
                        schema("exam_id!", integer("Exam id.")), c -> {
                            long id = c.args().num("exam_id");
                            c.courseOf(McpExamTools.COURSE_OF_EXAM, id, "Exam not found.");
                            return api(() -> transfer.transfer(id));
                        }),
                McpTool.write(t, "set_question_pairs", "Pair exam questions with earlier ones",
                        "Sets, for the listed questions of an exam, the earlier exam question each is the "
                                + "isomorphic version of and its recognition option; questions not listed keep "
                                + "theirs. Returns the transfer analysis. Ask the staff member first.",
                        schema("exam_id!", integer("Exam id."),
                                "pairs!", listOf(pair, "The pairs to set.")), c -> {
                            long id = c.args().num("exam_id");
                            c.courseOf(McpExamTools.COURSE_OF_EXAM, id, "Exam not found.");
                            PairsRequest req = new PairsRequest(pairs(c.args().raw("pairs")));
                            return api(() -> transfer.setPairs(id, req));
                        }));
    }

    private static CourseNoteRequest noteRequest(McpTool.Args a) {
        return new CourseNoteRequest(a.str("body"), a.optStr("topic"), a.optStr("student_no"), a.optNum("exam_id"));
    }

    private static List<PairRequest> pairs(JsonNode raw) {
        if (raw == null || !raw.isArray()) throw new IllegalArgumentException("The argument 'pairs' must be a list.");
        List<PairRequest> out = new ArrayList<>();
        for (JsonNode n : raw) {
            McpTool.Args a = new McpTool.Args(n);
            out.add(new PairRequest(a.num("question_id"), a.optNum("paired_question_id"),
                    a.optStr("recognition_choice")));
        }
        return out;
    }

    private static <T> T api(Supplier<T> call) {
        try {
            return call.get();
        } catch (ApiException e) {
            if (e.code() == ErrorCode.NOT_IN_ROSTER) {
                throw new IllegalArgumentException("This student number is not on the course roster.");
            }
            if (e.code() == ErrorCode.NOT_FOUND) throw new IllegalArgumentException("Not found.");
            if (e.code() == ErrorCode.VALIDATION_ERROR && !e.details().isEmpty()) {
                throw new IllegalArgumentException("The data is not valid: " + e.details());
            }
            throw new IllegalArgumentException(e.getMessage());
        }
    }
}
