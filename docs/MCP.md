# MCP server — technical reference

SIS has a built-in [MCP](https://modelcontextprotocol.io) server, so students can study the question pool from their
own AI agent and staff can run the course — roster, chapters and topics, question review, exams and results,
attendance — from theirs. Ported from question-pool (`docs/mcp.md` there), made course-aware and extended to the
other modules. This page is for people who run or change the site.

## Overview

| Item | Value |
|---|---|
| Endpoint | `<public base URL>/mcp` (`GET /api/mcp-token` returns it as `endpoint`) |
| Transport | Streamable HTTP, stateless: one JSON-RPC message per `POST`, plain `application/json` answer. No SSE stream, no `Mcp-Session-Id`. `GET` and `DELETE` answer `405`. Notifications and client responses answer `202`. |
| Protocol versions | `2025-11-25`, `2025-06-18`, `2025-03-26`, `2024-11-05` (the client's version is echoed if known, else the newest) |
| Auth | `Authorization: Bearer sis_…`, a personal token per person. Missing or wrong token → `401` with `WWW-Authenticate: Bearer realm="sis"`. `/mcp` is outside cookie auth and CSRF (`SecurityConfig`). |
| Capabilities | `tools`, `resources`, `prompts`, `logging` (no-op) |
| Dependencies | None. The protocol is written by hand in `McpController`. |
| AI cost | None. MCP tools never call OpenRouter; the user's own agent does the talking. |

There is no OAuth, so the claude.ai and ChatGPT web connectors cannot connect. Clients that let you set a header
work: Claude Code, Claude Desktop (through `mcp-remote`), VS Code, Cursor, Codex CLI, Gemini CLI.

## Code (`com.armikom.sis.agent`)

| File | Role |
|---|---|
| `McpController` | `/mcp`: token auth, JSON-RPC dispatch, `initialize` (role-specific `instructions`), tools, resources. While a message runs, the token's person is the Spring Security principal, so `CourseAccess` and the pool controllers work unchanged. |
| `McpTool` | Tool record (name, schema, audience, read-only flag, handler), schema helpers (every schema gets the optional `course` property), `Args` reader |
| `McpCall` | One tool call: person, arguments, course resolution + audience check |
| `McpCourses` | The person's pool courses and the `course` argument resolution |
| `McpToolProvider` | A bean that contributes tools; the controller collects every provider in `@Order` |
| `McpStudentTools` | Tools for everyone and for students; progress queries (also used by teacher tools) |
| `McpTeacherTools` | Staff tools of the pool: participation, review, flags, roster, chapters and topics, pool exams |
| `McpExamTools` | Staff tools for exams and results (`ExamService`, `ExamAnalysisService`) |
| `McpAttendanceTools` | Staff tools for attendance sessions and records (`SessionService`, `AttendanceService`) |
| `McpLearningTools` | Staff tools for the course memory: learning reports, course notes, transfer analysis (`ExamAnalysisService`, `CourseNoteService`, `TransferService`) |
| `McpPrompts` | Ready-made prompts |
| `McpTokenService` / `McpTokenController` | Tokens; `/api/mcp-token` (GET info, POST create/replace, DELETE) |

Tables (in `V1__init.sql`): `mcp_token`, `study_state`, `practice_answer`, `study_log`. Topic tools use `topic`,
`question_topic`, `exam_question_topic` (`V2__topics.sql`) through `PoolTopicController` / `Topics`; exam result
tools call `ExamService`.

Tools reuse the pool REST controllers (`PoolChapterController`, `PoolQuestionController`, `PoolStaffController`,
`PoolExamController`) and core's `RosterService`, so every rule applies in the same way: attempt first, first
answer counts, question limit per chapter, closed chapters, note required for REVISE/REJECT, pool switched on, and
so on.

## Courses

- A person's **MCP courses** are the not archived courses with a live enrollment, any role (exams, attendance,
  topics and the roster do not need the pool). `list_courses` shows them with the role and the `pool` flag; pool
  tools in a course without the pool fail with "The question pool is not enabled for this course." (409 for staff,
  404 for students on the REST API, the same sentence).
- Every tool takes an optional `course` argument: the course code (spaces and case ignored, e.g. `SENG403`) or the
  course id. Without it, the person's only pool course is used; with two or more the tool returns an error that
  lists the courses and asks for `course`. A code that exists in several terms needs the id.
- Tools addressed by a question, flag, comment or exam id (`get_question`, `answer_question`, `decide_question`,
  `resolve_flag`, `get_exam`, …) take the course from that row; `course` is not needed.
- **Audience per course:** student tools (`S`) need a STUDENT enrollment in that course; teacher tools (`I`) need
  OWNER/INSTRUCTOR/ASSISTANT there (or system admin). `tools/list` shows `S` tools to people with any student pool
  course and `I` tools to people with any staff course (or admins); `ALL` tools to everyone.
- System admins may address any course by id or code even without an enrollment.

## Tokens

- One token per person (`mcp_token.person_id` is unique). Creating a new one replaces the old one.
- Format `sis_` + 43 random URL-safe characters. Only the SHA-256 hash and a short hint (`sis_abc…wxyz`) are stored.
- `last_used_at` is updated at most once a minute.
- A token only works while the person is active and not deleted.
- Staff see in `class_overview` who has a token and when it was last used.

## Tools

`ALL` = everyone, `S` = students of the course, `I` = staff of the course. Read-only tools carry
`readOnlyHint: true`. All take `course?` (not repeated below).

### Shared (ALL)

| Tool | Arguments | Notes |
|---|---|---|
| `list_courses` | — | My pool courses: `id`, `code`, `name`, `term`, `language`, `role`, `staff` |
| `whoami` | — | Nickname, courses; for the course (if it can be decided) role and question limit. The real name only for staff. |
| `list_chapters` | — | Chapters with approved count and own numbers |
| `read_chapter` | `chapter`, `language` (`en`/`tr`) | Markdown text |
| `list_questions` | `chapter` | Stems of approved and waiting questions (for duplicate checks) |
| `get_question` | `question_id` | Key, reasons and explanation hidden until answered (except author and staff) |
| `get_comments` | `question_id` | Only after the question is answered |
| `post_comment` | `question_id`, `body`, `parent_id?` | |
| `list_topics` | `chapter?` | Topics of the course (numbered sections of the chapter texts) with `question_count` (approved linked) |
| `read_topic` | `topic` (id) or `chapter` + `number`, `lang?` (`en`/`tr`, default course language) | Section text in Markdown; falls back to the other language with a `note` |

`chapter` is always the chapter **number** within the course.

### Students (S)

| Tool | Arguments | Notes |
|---|---|---|
| `my_overview` | — | Start of a session: `course` (with `pool`), `exams` (published totals), `weak_topics` (5), `pool` (totals, suggestion, recent sessions; a sentence when the pool is off) |
| `get_progress` | — | `weak_topics` (top 5 of `review_topics`); per chapter: `can_answer`, `answered`, `first_try_correct`, `not_answered`, `to_review`, `practice_answers`, `my_questions`, `my_approved`, `questions_to_write`, `study_status`, `confidence`, `notes`; totals; last 5 diary entries; `suggestion` |
| `next_question` | `chapter?`, `topic?` (id) | Random approved, unanswered, not own; lowest chapter first; `topic` = only questions linked to it. No key. |
| `answer_question` | `question_id`, `selected` | Writes `question_attempt` (first answer). Refuses if already answered. |
| `next_review_question` | `chapter?`, `topic?` (id) | Answered questions, last answer wrong first, then the oldest seen. No key. |
| `practice_answer` | `question_id`, `selected` | Writes `practice_answer`; never changes the first answer |
| `update_study_state` | `chapter`, `status?`, `confidence?` (1–5), `notes?` (≤4000) | Upsert; missing fields keep their value; notes replace |
| `my_exam_results` | `exam_id?` | Without: published exams with totals (`GET /api/courses/{id}/my-results`). With: the result detail of `GET …/my-results/{examId}` (questions with answer, key, options + rationales, explanation, topics, class stats; `stats`; `reviewTopics`) |
| `review_topics` | — | Weak topics, weakest first: `exam_missed`/`exam_total` (published exams, same rules as the result page), `pool_wrong`/`pool_answered` (first answers to approved linked questions), `unanswered_questions` |
| `log_study_session` | `summary` (≤1500), `chapter?` | Appends to `study_log` |
| `flag_question` | `question_id`, `reason` | |
| `my_questions` | — | |
| `submit_question` | `chapter`, `stem`, `option_a..d`, `correct`, `rationale_a..d`, `reference`, `topic_ids?` | Same checks as the web form; starts the AI check |
| `revise_question` | `question_id` + changed fields (incl. `topic_ids`) | Missing fields are taken from the current question |

"To review" means: the latest answer of the student to that question (practice answer if any, else the first
answer) was wrong. Diary entries without a chapter belong to no course: the student sees them in `get_progress` of
every course, staff do not see them in `student_detail`.

### Staff (I)

| Tool | Arguments | Notes |
|---|---|---|
| `class_overview` | — | Participation report of the course + `has_mcp_token`, `mcp_last_used_at` |
| `student_detail` | `student` (id, e-mail, number, nickname or part of the name) | Detail + `progress`, `study_log` (20), `mcp`; several matches → list |
| `study_overview` | — | Per chapter counts of study states, average confidence, practice numbers; up to 200 student notes |
| `import_students` | `csv` | Core roster import, mode MERGE (never removes). Lines `number, name[, e-mail]` or `e-mail, name, number`; a student number is required. |
| `question_counts` | — | Per chapter by state |
| `list_questions_for_review` | `status?` (default `PENDING`), `chapter?` | All fields, parsed AI review, real author name |
| `decide_question` | `question_id`, `action` (`APPROVE`/`REVISE`/`REJECT`), `note?` | Note required except APPROVE; APPROVE starts the AI explanation |
| `edit_question` | `question_id` + changed fields | State does not change |
| `question_stats` | `chapter?`, `min_answers?` (default 1) | Approved questions, `correct_pct`, `chose_a..d`, open flags; hardest first |
| `list_flags` | `include_resolved?` | |
| `resolve_flag` | `flag_id` | |
| `hide_comment` | `comment_id` | `destructiveHint: true` |
| `course_roster` | — | Roster of the course: `personId`, `studentNo`, `fullName`, `email` |
| `add_student` | `student_no`, `full_name`, `email?` | One roster entry (`RosterService.add`); many → `import_students` |
| `set_chapter_open` | `chapter`, `open` | |
| `create_chapter` | `number`, `title`, `doc_en?`, `doc_tr?`, `open?` | Topics derived at once; returns the chapter with its topics |
| `update_chapter` | `chapter` + any of `number`, `title`, `doc_en`, `doc_tr`, `open` | A text replaces the whole text of that language (read it first); topics re-derived, ids stay |
| `set_question_topics` | `question_id`, `topic_ids` | Replaces the topics (`[]` clears), any state |
| `sync_topics` | `chapter?` | Re-derives topics from the chapter text(s); ids stay, linked topics are never deleted |
| `topic_stats` | `chapter?` | Per topic: `linked_questions`, `approved_questions`, `first_answers`, `first_answer_correct_pct`, `exam_questions`, `exam_answers`, `exam_correct_pct` (full points, effective exam topics, all exams) |
| `publish_exam` | `exam_id`, `published?` (default true) | Publishes / hides exam results for students |
| `create_exam_from_pool` | `title`, `questions_per_chapter` (`{"6": 3}`, chapter numbers), `forms?`, `skip_flagged?` | Draws approved pool questions into a new exam; fails and saves nothing if a chapter is short. The result's `id` is an exam `get_exam` shows and the exam tools edit |

Not available by MCP on purpose: deleting people, roster entries, exams or sessions, exam result deletion, frame
images, the session key / display config, the AI helper of the discussion thread (it would spend the site's
OpenRouter money).

### Staff (I) — exams (`McpExamTools`)

Reading and editing exams, their results and the analysis through `ExamService` / `ExamAnalysisService`, the same
code as the exam screens (roster-only results, label sets, consecutive groups, rescoring on a key change, answers
dropped on a type change). Tools addressed by `exam_id` or `question_id` take the course from that row;
`question_id` is always the **exam question** id (from `get_exam`), not a pool question id.

| Tool | Arguments | Notes |
|---|---|---|
| `list_exams` | — | `ExamSummaryDto` per exam: id, title, date, forms, question count, total points, results, average, published |
| `get_exam` | `exam_id` | Full `ExamDto`: groups and every question with id, position, printed `label`, type, text, html, topic, points, `choiceLabels`, key, options with rationales, explanation, `topicIds` + effective `topics` |
| `create_exam` | `title`, `exam_date?` (YYYY-MM-DD), `forms?` (1-4), `seed?`, `questions` (list of question objects), `groups?` (`{ref, text?, html?}`) | Exam from scratch; questions stored in the order sent; a group's questions must be consecutive. Ask first. |
| `update_exam` | `exam_id`, `title` + the fields of `create_exam`; questions carry `id` to be kept; groups `{id?, ref, text?, html?}` | **Replaces the whole exam** like `PUT /api/exams/{id}`: a question left out is deleted with every answer to it; a group not sent back (with `id` + `ref`, and its questions with that `group_ref`) is dropped. `exam_date`/`forms`/`seed` not sent keep their value. Prefer the per-question tools. |
| `add_exam_question` | `exam_id` + one question's fields, `position?` (1-based, default last) | Reads the exam, keeps everything, adds the question. `group_ref` `g<groupId>` (the groups of `get_exam`) puts it in an existing group. |
| `update_exam_question` | `question_id` + any question fields | Patch: only sent fields change. Notes for students: `explanation`, `html`, `options[].rationale`. Key/points/label change rescores the stored answers; a type change drops them. |
| `remove_exam_question` | `question_id` | `destructiveHint: true`. Deletes the question and all answers to it; ask the staff member first. |
| `set_exam_question_topics` | `question_id`, `topic_ids` | Replaces the explicit topics (`[]` clears); ids from `list_topics`. The pool question's topics are inherited in addition. |
| `exam_results` | `exam_id` | `ExamResultDto` per student: number, name, form, note, total, graded count, `answers[]` (`questionId`, `answer`, `points`) |
| `save_exam_result` | `exam_id`, `student_no`, `answers?` (`{question_id, answer?, points?}`), `note?`, `form?` | Upsert of one sheet. Roster students only (clear error otherwise). CHOICE scored from the key; OPEN/FREE need `points`. Answers not sent are removed from the sheet. |
| `exam_analysis` | `exam_id` | `ExamAnalysisDto`: average/median/min/max, per question success rate and choice counts, per topic, per student with weak topics |

### Question object

`type` (`CHOICE`, `OPEN`, `FREE`) and `max_points` are required for new questions; everything else optional:
`text`, `html`, `topic` (free-text label), `choice_labels` (`"ABCD"`, `"DY"`, `"TF"`; 2-10 distinct characters) or
`choice_count` (A.. of that many), `correct_choice`, `pool_question_id`, `topic_ids`, `explanation`,
`options` (`{letter, text?, rationale?}`), `group_ref`, `sub_label`; `id` only in `update_exam`.

Notes:

- **Argument names are snake_case** (MCP convention here); camelCase aliases (`maxPoints`, `questionId`, …) are
  accepted too. **Results are the exam module's camelCase DTOs** (`ExamDto`, `ExamResultDto`, `ExamAnalysisDto`)
  unchanged, as `publish_exam` and `my_exam_results` already return them — the web page and the agent see the same
  data.
- **Replace semantics.** `ExamService.create/update` take the whole exam. `update_exam` exposes that as is; the
  per-question tools read the exam, round-trip it through `toRequest(ExamDto)` (groups with their ids as ref
  `g<id>`, questions with ids, topics, options, explanation and html) and send it back with one change, so nothing
  else is touched. `explanation`/`html` stored as null are sent back as `""` (clears = stays empty).
- `create_exam_from_pool` (in `McpTeacherTools`) draws approved pool questions into a new exam; its result's `id`
  is an exam that `get_exam` shows and these tools can edit. The pool-based `list_exams` / `get_exam` were replaced
  by the ones above.
- Validation errors from the service (`ApiException` `VALIDATION_ERROR`) reach the agent with the field details
  (`questions[2].groupRef`, `answers[0].answer`, …); a student number that is not on the roster gets an English
  message pointing to `course_roster` / `add_student`.
- Not available by MCP on purpose: deleting an exam, mailing results (`notify`), drafts, CSV export.

### Staff (I) — course memory (`McpLearningTools`)

Learning reports across exams, the staff's course notes (`course_note`, `V6`) and the transfer analysis of an exam
whose questions are paired with questions of earlier exams (`exam_question.paired_question_id`,
`recognition_choice`). Notes are staff only; students never see them. Deleting a note is left to the site.

| Tool | Arguments | Notes |
|---|---|---|
| `course_learning` | — | `CourseLearningDto`: per topic label success and weak students, per student percent and weak topics (point-weighted) |
| `student_learning` | `student_no` | `StudentLearningDto`: exams, topics, missed questions |
| `list_course_notes` | `student_no`?, `topic`?, `exam_id`? | Notes newest first; read before planning |
| `add_course_note` | `body`, `topic`?, `student_no`?, `exam_id`? | Write; student must be on the roster, exam in the course |
| `update_course_note` | `note_id`, `body`, `topic`?, `student_no`?, `exam_id`? | Replaces every field |
| `transfer_analysis` | `exam_id` | `TransferDto`: per question drop vs. the pair on the same students (flag > 15 points), recognition option share (flag > 10%), per student flags (≥ 90% before and < 50% now, or 3+ recognition options), class band (≥ 85% / 70–85% / < 70%), candidate questions |
| `set_question_pairs` | `exam_id`, `pairs[{question_id, paired_question_id?, recognition_choice?}]` | Only listed questions change; no `paired_question_id` clears the pair |

### Staff (I) — attendance (`McpAttendanceTools`)

Attendance sessions and records through `SessionService`, `AttendanceService`, `CourseStudentController` and
`CsvExportService`. A `session_id` / `attendance_id` finds its course itself and checks that the caller is staff
there.

| Tool | Arguments | Notes |
|---|---|---|
| `list_sessions` | `status?` (`DRAFT`/`OPEN`/`CLOSED`) | Session summaries of the course, newest first: status, `closesAt`, `attendanceCount`, `flaggedPendingCount` |
| `get_session` | `session_id` | Session detail as `GET /api/sessions/{id}` (settings, thresholds, times, `joinUrl` when not DRAFT). Never the session key or display config |
| `create_session` | `title`, `duration_minutes?`, `classroom?` (id or exact name), `required_scans?`, `geo_mode?`, `ble_mode?`, `frame_capture?`, `selfie_capture?` | Creates a DRAFT session (not open). Ask first. Unset settings take the site defaults; `classroom` is looked up among classrooms owned by the caller or any staff of the course |
| `open_session` | `session_id` | DRAFT → OPEN. The QR display stays on the web site |
| `extend_session` | `session_id`, `minutes` | OPEN only (1–240) |
| `close_session` | `session_id` | OPEN → CLOSED |
| `reopen_session` | `session_id`, `minutes?` (default 15) | CLOSED → OPEN with a new code |
| `session_attendances` | `session_id`, `only?` (`PENDING`/`PRESENT`/`REJECTED`/`EXCUSED`) | `AttendanceDto` list, newest first; staff see flags, latency, thresholds, geo, BLE, device hint, note |
| `decide_attendance` | `attendance_id`, `decision` (`APPROVED`/`REJECTED`/`EXCUSED`/`NONE`; `APPROVE`/`REJECT` accepted), `note?` | Teacher decision; ask before rejecting |
| `add_attendance` | `session_id`, `student_numbers` (list), `note?`, `excused?` | Bulk manual attendance (MANUAL, approved; with `excused: true` recorded as EXCUSED = izinli, the reason in `note`). Result `{added, skipped, errors, notInRoster}`; only roster students are recorded. Ask first |
| `remove_attendance` | `attendance_id` | Deletes the record and its frame. `destructiveHint: true`; ask first |
| `rejected_attempts` | `session_id`, `state?` (`SCANNING`/`COMPLETED`/`REJECTED`/`EXPIRED`, default `REJECTED`) | Check-in attempts: `studentNo`, `resultCode`, `deviceHint`, `conflictStudentNo`, `createdAt` |
| `attendance_report` | — | `sessions` (opened sessions: id, title, opened_at, status) and `students`: one row per roster student with `student_no`, `full_name`, `sessions`, `present`, `pending`, `rejected`, `excused`, `absent`, `present_pct` (excused sessions left out of the base; null when the base is 0) |
| `student_attendance` | `student` (number, e-mail, id or part of the name) | `GET /api/courses/{id}/students/{personId}` result: profile + one row per opened session (PRESENT/PENDING/REJECTED/ABSENT). Several matches → `{message, matches}` |
| `session_export` | `session_id` | `{filename, csv}`: the same CSV as `GET /api/sessions/{id}/export.csv` (BOM, `;`, Turkish headers, roster students who did not attend) |

Notes:

- State rules: PRESENT = teacher approved, or accepted without a decision; PENDING = flagged without a decision;
  REJECTED = teacher rejected; ABSENT = no record in an opened session (same as the staff student page).
- `joinUrl` uses the configured public base URL (`app.public-base-url`), not the request host, since an MCP client
  may talk to the server through any hostname.
- Errors come back as tool errors (`isError: true`): state conflicts of the session service (`CONFLICT: …`),
  unknown ids ("Session not found."), bad enum values, and the audience check. A student token does not see these
  tools (`-32602 Unknown tool`).
- Not available by MCP on purpose: the session key / display config (`display-config`), frame images, deleting
  sessions, calibration runs, re-evaluation of thresholds.

## Prompts and resources

- Student prompts: `study_chapter(week, course?)`, `quiz_me(week?, count?, course?)`, `review_mistakes(week?,
  course?)`, `improve_my_question(week, course?)` (`week` = chapter number), `review_exam(exam?, course?)` (missed
  topics of a published exam: `my_exam_results` → `read_topic` → explain with options/rationales → practise with
  `next_question(topic)`), `study_plan(course?)` (`my_overview` → weak topics → a 7-day plan).
- Staff prompts: `review_pending(week?, course?)`, `weekly_report(course?)`, `tag_exam_topics(exam?, course?)`
  (propose topics for every question of an exam, link them with `set_exam_question_topics` after approval).
- Resources: `sis://courses/<courseId>/chapters/<number>/<en|tr>` (Markdown) for every chapter of the person's pool
  courses, also as the template `sis://courses/{course_id}/chapters/{number}/{language}`.

## Behaviour rules for agents

`initialize` returns `instructions` that the client gives to the model (staff text, student text, or both for a
person who is staff in one course and student in another):

- **Students:** start with `my_overview`; in a course without the pool study with the chapter texts, topics and exam
  results; never reveal or hint the key before the student chooses; never choose for the student; start with
  `get_progress`, save weak points, end with `log_study_session`; give feedback on questions but do not write them;
  ask before posting, flagging or submitting; no lab work; simple English, Turkish when the student writes Turkish;
  staff can read the study state.
- **Staff:** ask before every change; notes to students in simple English; never show real names to students.

The server enforces the hard rules (hidden key, first answer, limits). The soft rules depend on the agent.

## Errors

- JSON-RPC errors: `-32700` bad JSON, `-32600` not an object (batches are not supported), `-32601` unknown method,
  `-32602` unknown tool/prompt or missing prompt argument, `-32002` unknown resource, `-32001` (with HTTP 401) bad
  token.
- Tool errors come back as a normal result with `isError: true` and a sentence the agent can act on (for example
  "Answer the question first." or the course-selection message). Unexpected exceptions are logged with the person
  id and return a general message.
- Every successful tool call is logged at INFO: `MCP tool <name> by person <id>`.

## Adding a tool

1. Add an `McpTool.read(...)` or `McpTool.write(...)` entry to `tools()` in `McpStudentTools`, `McpTeacherTools`,
   `McpExamTools` or `McpAttendanceTools` (a new group is a new `McpToolProvider` bean with an `@Order`).
   Choose the audience; describe it in simple English, because the model reads the description.
2. Build the schema with `schema("name!", str(...), "other", integer(...))` (`!` = required; `course` is added).
3. Get the course with `call.courseId()` (from `course` / default) or `call.courseOfQuestion(id)` /
   `call.courseOf(sql, id, msg)`; these also check the audience. Read arguments with `call.args()`.
4. Throw `IllegalArgumentException` or `PoolException` with a clear message; it reaches the agent as a tool error.
   Prefer calling an existing controller method, so the web rules stay in one place.
5. Add it to the tool tables in this file.

## Testing by hand

```bash
TOKEN=sis_...   # POST /api/mcp-token (or the AI agent page)
URL=http://localhost:8080/mcp
call() { curl -s $URL -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' \
  -H 'Accept: application/json, text/event-stream' -d "$1"; echo; }

call '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"curl","version":"1"}}}'
call '{"jsonrpc":"2.0","id":2,"method":"tools/list"}'
call '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"list_courses","arguments":{}}}'
call '{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"get_progress","arguments":{"course":"SENG403"}}}'
```

Or with Claude Code: `claude mcp add --transport http sis $URL --header "Authorization: Bearer $TOKEN"`.
