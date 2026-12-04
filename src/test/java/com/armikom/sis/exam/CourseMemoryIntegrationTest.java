package com.armikom.sis.exam;

import com.armikom.sis.support.ApiTestSupport;
import com.armikom.sis.support.PostgresTestcontainer;
import com.armikom.sis.support.TestClockConfig;
import com.armikom.sis.support.TestPeople;
import org.junit.jupiter.api.Test;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.context.annotation.Import;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.test.context.ActiveProfiles;
import tools.jackson.databind.JsonNode;

import java.util.*;

import static org.junit.jupiter.api.Assertions.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

/** Course notes (staff course memory), question pairs and the transfer analysis, over REST and MCP. */
@SpringBootTest
@AutoConfigureMockMvc
@ActiveProfiles("test")
@Import({TestClockConfig.class, PostgresTestcontainer.class, TestPeople.Config.class})
class CourseMemoryIntegrationTest extends ApiTestSupport {

    static final double EPS = 1e-9;

    static Map<String, Object> map(Object... pairs) {
        Map<String, Object> m = new LinkedHashMap<>();
        for (int i = 0; i < pairs.length; i += 2) m.put((String) pairs[i], pairs[i + 1]);
        return m;
    }

    static Map<String, Object> choice(String topic, String key) {
        return map("type", "CHOICE", "topic", topic, "maxPoints", 4, "choiceLabels", "ABCD", "correctChoice", key);
    }

    JsonNode exam(User owner, CourseRef c, String title, String date, List<Map<String, Object>> qs) throws Exception {
        return body(doPost(owner, "/api/courses/" + c.id() + "/exams",
                map("title", title, "examDate", date, "questions", qs)).andExpect(status().isCreated()));
    }

    void sheet(User owner, JsonNode exam, User student, String... answers) throws Exception {
        List<Map<String, Object>> as = new ArrayList<>();
        for (int i = 0; i < answers.length; i++) {
            as.add(map("questionId", exam.get("questions").get(i).get("id").asLong(), "answer", answers[i]));
        }
        doPut(owner, "/api/exams/" + exam.get("id").asLong() + "/results/" + student.studentNo(), map("answers", as))
                .andExpect(status().isOk());
    }

    static long qid(JsonNode exam, int i) {
        return exam.get("questions").get(i).get("id").asLong();
    }

    @Test
    void courseNotes() throws Exception {
        User owner = newStaff();
        CourseRef c = newCourse(owner, false, 3);
        User s1 = newStudent(c);
        User s2 = newStudent(c);
        JsonNode e = exam(owner, c, "Quiz", "2026-11-19", List.of(choice("Week 1", "A")));
        long examId = e.get("id").asLong();
        String base = "/api/courses/" + c.id() + "/notes";

        JsonNode classNote = body(doPost(owner, base, map("body", "  RIPR did not transfer  ", "topic", "Week 1",
                "examId", examId)).andExpect(status().isCreated()));
        assertEquals("RIPR did not transfer", classNote.get("body").asString());
        assertEquals("Week 1", classNote.get("topic").asString());
        assertEquals("Quiz", classNote.get("examTitle").asString());
        assertTrue(classNote.get("studentNo").isNull());
        assertEquals(owner.name(), classNote.get("authorName").asString());

        JsonNode studentNote = body(doPost(owner, base, map("body", "Recognition suspected", "studentNo",
                s1.studentNo())).andExpect(status().isCreated()));
        assertEquals(s1.studentNo(), studentNote.get("studentNo").asString());
        assertEquals(s1.name(), studentNote.get("fullName").asString());

        assertEquals(2, body(doGet(owner, base).andExpect(status().isOk())).size());
        JsonNode only = body(doGet(owner, base + "?studentNo=" + s1.studentNo()).andExpect(status().isOk()));
        assertEquals(1, only.size());
        assertEquals("Recognition suspected", only.get(0).get("body").asString());
        assertEquals(1, body(doGet(owner, base + "?topic=Week 1")).size());
        assertEquals(1, body(doGet(owner, base + "?examId=" + examId)).size());
        assertEquals(0, body(doGet(owner, base + "?studentNo=" + s2.studentNo())).size());

        // Update replaces every field (the student is untied when not sent).
        long noteId = studentNote.get("id").asLong();
        JsonNode updated = body(doPut(owner, "/api/notes/" + noteId, map("body", "Talk to the student",
                "topic", "Week 1")).andExpect(status().isOk()));
        assertTrue(updated.get("studentNo").isNull());
        assertEquals("Week 1", updated.get("topic").asString());

        // Validation.
        doPost(owner, base, map("body", "  ")).andExpect(status().isBadRequest());
        doPost(owner, base, map("body", "x".repeat(5001))).andExpect(status().isBadRequest());
        doPost(owner, base, map("body", "x", "topic", "t".repeat(121))).andExpect(status().isBadRequest());
        doPost(owner, base, map("body", "x", "studentNo", "999999999")).andExpect(status().isConflict());
        CourseRef other = newCourse(owner, false, 3);
        long otherExam = exam(owner, other, "Other", null, List.of(choice(null, "A"))).get("id").asLong();
        doPost(owner, base, map("body", "x", "examId", otherExam)).andExpect(status().isBadRequest());

        // Students and staff of other courses cannot read or change notes.
        doGet(s1, base).andExpect(status().isForbidden());
        doPost(s1, base, map("body", "x")).andExpect(status().isForbidden());
        User stranger = newStaff();
        doGet(stranger, base).andExpect(status().is4xxClientError());
        doPut(stranger, "/api/notes/" + noteId, map("body", "x")).andExpect(status().is4xxClientError());
        doDelete(stranger, "/api/notes/" + noteId).andExpect(status().is4xxClientError());

        // Deleting the exam keeps the note, untied.
        doDelete(owner, "/api/exams/" + examId).andExpect(status().isNoContent());
        JsonNode kept = body(doGet(owner, base));
        assertEquals(2, kept.size());
        kept.forEach(n -> assertTrue(n.get("examId").isNull()));

        doDelete(owner, "/api/notes/" + noteId).andExpect(status().isNoContent());
        doDelete(owner, "/api/notes/" + noteId).andExpect(status().isNotFound());
        assertEquals(1, body(doGet(owner, base)).size());
    }

    @Test
    void transferAnalysis() throws Exception {
        User owner = newStaff();
        CourseRef c = newCourse(owner, false, 3);
        User a = newStudent(c), b = newStudent(c), d = newStudent(c), late = newStudent(c);
        JsonNode mid = exam(owner, c, "Midterm", "2026-11-12",
                List.of(choice("Week 1", "B"), choice("Week 5", "A"), choice("Week 7", "C")));
        // a, b, d answer everything right on the midterm; late misses it.
        for (User u : List.of(a, b, d)) sheet(owner, mid, u, "B", "A", "C");
        JsonNode quiz = exam(owner, c, "Lab Quiz 1", "2026-11-19",
                List.of(choice("Week 1", "D"), choice("Week 5", "C"), choice("Week 7", "A")));
        long quizId = quiz.get("id").asLong();
        sheet(owner, quiz, a, "D", "C", "A");    // transfers
        sheet(owner, quiz, b, "B", "A", "A");    // picks both recognition options
        sheet(owner, quiz, d, "C", "C", "B");    // 1/3
        sheet(owner, quiz, late, "D", "C", "A"); // no midterm result

        String url = "/api/exams/" + quizId;
        JsonNode none = body(doGet(owner, url + "/transfer").andExpect(status().isOk()));
        assertEquals(0, none.get("pairedQuestions").asInt());
        assertTrue(none.get("band").isNull());
        assertEquals(1, none.get("candidates").size());
        assertEquals(3, none.get("candidates").get(0).get("questions").size());

        List<Map<String, Object>> pairs = List.of(
                map("questionId", qid(quiz, 0), "pairedQuestionId", qid(mid, 0), "recognitionChoice", "b"),
                map("questionId", qid(quiz, 1), "pairedQuestionId", qid(mid, 1), "recognitionChoice", "A"),
                map("questionId", qid(quiz, 2), "pairedQuestionId", qid(mid, 2)));
        JsonNode t = body(doPut(owner, url + "/pairs", map("pairs", pairs)).andExpect(status().isOk()));
        assertEquals(3, t.get("pairedQuestions").asInt());
        assertEquals(4, t.get("participants").asInt());

        JsonNode q1 = t.get("questions").get(0);
        assertEquals("Midterm", q1.get("pairedExamTitle").asString());
        assertEquals("1", q1.get("pairedLabel").asString());
        assertEquals("B", q1.get("recognitionChoice").asString());
        assertEquals(4, q1.get("answered").asInt());
        assertEquals(0.5, q1.get("rate").asDouble(), EPS);               // a + late of 4
        assertEquals(3, q1.get("sameStudents").asInt());
        assertEquals(1.0 / 3, q1.get("rateSameStudents").asDouble(), EPS);
        assertEquals(1.0, q1.get("pairedRate").asDouble(), EPS);
        assertEquals(2.0 / 3, q1.get("drop").asDouble(), EPS);
        assertTrue(q1.get("dropFlag").asBoolean());
        assertEquals(1, q1.get("recognitionCount").asInt());
        assertEquals(0.25, q1.get("recognitionShare").asDouble(), EPS);
        assertTrue(q1.get("recognitionFlag").asBoolean());
        assertEquals(1, q1.get("choiceCounts").get("C").asInt());

        JsonNode q3 = t.get("questions").get(2);
        assertTrue(q3.get("recognitionChoice").isNull());
        assertTrue(q3.get("recognitionCount").isNull());
        assertEquals(1.0 / 3, q3.get("drop").asDouble(), EPS);           // a, b right; d wrong

        assertEquals(2, t.get("recognitionPicks").asInt());
        assertEquals(8, t.get("recognitionOpportunities").asInt());
        assertEquals(1, t.get("studentsWithRecognition").asInt());
        // Averages: a 1, b 1/3, d 1/3, late 1 → 2/3 → RECOGNITION band.
        assertEquals(2.0 / 3, t.get("average").asDouble(), EPS);
        assertEquals(1.0, t.get("earlierAverage").asDouble(), EPS);
        assertEquals("RECOGNITION", t.get("band").asString());

        Map<String, JsonNode> students = new HashMap<>();
        t.get("students").forEach(s -> students.put(s.get("studentNo").asString(), s));
        assertTrue(students.get(b.studentNo()).get("flagged").asBoolean());
        assertEquals(List.of("1-B", "2-A"), strings(students.get(b.studentNo()).get("recognitionChoices")));
        assertTrue(students.get(d.studentNo()).get("flagged").asBoolean());     // 100% before, 33% now
        assertFalse(students.get(a.studentNo()).get("flagged").asBoolean());
        assertTrue(students.get(late.studentNo()).get("earlierPercent").isNull());
        assertFalse(students.get(late.studentNo()).get("flagged").asBoolean());
        assertTrue(t.get("students").get(0).get("flagged").asBoolean());          // flagged first

        // Pairs survive an exam update that keeps the question ids; clearing one pair leaves the others.
        JsonNode full = body(doGet(owner, url));
        doPut(owner, url, map("title", "Lab Quiz 1", "examDate", "2026-11-19",
                "questions", List.of(full.get("questions").get(0), full.get("questions").get(1),
                        full.get("questions").get(2)))).andExpect(status().isOk());
        JsonNode cleared = body(doPut(owner, url + "/pairs",
                map("pairs", List.of(map("questionId", qid(quiz, 2), "pairedQuestionId", null))))
                .andExpect(status().isOk()));
        assertEquals(2, cleared.get("pairedQuestions").asInt());
        assertEquals("B", cleared.get("questions").get(0).get("recognitionChoice").asString());

        // Validation: own exam, other course, recognition = key / out of range, duplicates, foreign question.
        doPut(owner, url + "/pairs", map("pairs", List.of(map("questionId", qid(quiz, 0),
                "pairedQuestionId", qid(quiz, 1))))).andExpect(status().isBadRequest());
        CourseRef other = newCourse(owner, false, 3);
        JsonNode foreign = exam(owner, other, "Other", null, List.of(choice(null, "A")));
        doPut(owner, url + "/pairs", map("pairs", List.of(map("questionId", qid(quiz, 0),
                "pairedQuestionId", qid(foreign, 0))))).andExpect(status().isBadRequest());
        doPut(owner, url + "/pairs", map("pairs", List.of(map("questionId", qid(quiz, 0),
                "pairedQuestionId", qid(mid, 0), "recognitionChoice", "D")))).andExpect(status().isBadRequest());
        doPut(owner, url + "/pairs", map("pairs", List.of(map("questionId", qid(quiz, 0),
                "pairedQuestionId", qid(mid, 0), "recognitionChoice", "E")))).andExpect(status().isBadRequest());
        doPut(owner, url + "/pairs", map("pairs", List.of(map("questionId", qid(quiz, 0)),
                map("questionId", qid(quiz, 0))))).andExpect(status().isBadRequest());
        doPut(owner, url + "/pairs", map("pairs", List.of(map("questionId", qid(mid, 0)))))
                .andExpect(status().isBadRequest());
        doGet(a, url + "/transfer").andExpect(status().isForbidden());
        doPut(a, url + "/pairs", map("pairs", List.of())).andExpect(status().isForbidden());

        // Deleting the earlier exam unpairs the questions.
        doDelete(owner, "/api/exams/" + mid.get("id").asLong()).andExpect(status().isNoContent());
        assertEquals(0, body(doGet(owner, url + "/transfer")).get("pairedQuestions").asInt());
    }

    @Test
    void mcpTools() throws Exception {
        User owner = newStaff();
        CourseRef c = newCourse(owner, false, 3);
        User s = newStudent(c);
        JsonNode mid = exam(owner, c, "Midterm", "2026-11-12", List.of(choice("Week 1", "B")));
        JsonNode quiz = exam(owner, c, "Quiz", "2026-11-19", List.of(choice("Week 1", "D")));
        sheet(owner, mid, s, "B");
        sheet(owner, quiz, s, "B");
        String token = body(doPost(owner, "/api/mcp-token", null).andExpect(status().isOk())).get("token").asString();

        JsonNode note = call(token, "add_course_note", map("course", c.code(), "body", "Week 1 did not transfer",
                "topic", "Week 1", "student_no", s.studentNo(), "exam_id", quiz.get("id").asLong()));
        assertEquals(s.studentNo(), note.get("studentNo").asString());
        JsonNode list = call(token, "list_course_notes", map("course", c.code(), "student_no", s.studentNo()));
        assertEquals(1, list.size());
        JsonNode changed = call(token, "update_course_note", map("note_id", note.get("id").asLong(),
                "body", "Changed"));
        assertEquals("Changed", changed.get("body").asString());
        assertTrue(changed.get("topic").isNull());

        JsonNode t = call(token, "set_question_pairs", map("exam_id", quiz.get("id").asLong(), "pairs",
                List.of(map("question_id", qid(quiz, 0), "paired_question_id", qid(mid, 0),
                        "recognition_choice", "B"))));
        assertEquals(1, t.get("pairedQuestions").asInt());
        assertEquals(1, call(token, "transfer_analysis", map("exam_id", quiz.get("id").asLong()))
                .get("recognitionPicks").asInt());
        assertEquals(2, call(token, "course_learning", map("course", c.code())).get("exams").size());
        assertEquals(s.studentNo(), call(token, "student_learning", map("course", c.code(), "student_no",
                s.studentNo())).get("studentNo").asString());

        // Students do not get these tools.
        String st = body(doPost(s, "/api/mcp-token", null).andExpect(status().isOk())).get("token").asString();
        JsonNode r = rpc(st, "tools/call", map("name", "list_course_notes", "arguments", map("course", c.code())));
        assertEquals(-32602, r.get("error").get("code").asInt());
    }

    // ---- helpers ---------------------------------------------------------------------------------

    static List<String> strings(JsonNode array) {
        List<String> out = new ArrayList<>();
        array.forEach(n -> out.add(n.asString()));
        return out;
    }

    JsonNode rpc(String token, String method, Object params) throws Exception {
        Map<String, Object> msg = map("jsonrpc", "2.0", "id", next(), "method", method, "params", params);
        var req = post("/mcp").contentType(MediaType.APPLICATION_JSON).content(toJson(msg))
                .header(HttpHeaders.AUTHORIZATION, "Bearer " + token);
        return body(mvc.perform(req).andExpect(status().isOk()));
    }

    JsonNode call(String token, String tool, Map<String, Object> args) throws Exception {
        JsonNode r = rpc(token, "tools/call", map("name", tool, "arguments", args));
        assertTrue(r.path("error").isMissingNode(), "unexpected error: " + r);
        String text = r.get("result").get("content").get(0).get("text").asString();
        assertFalse(r.get("result").get("isError").asBoolean(), tool + " failed: " + text);
        return json.readTree(text);
    }
}
