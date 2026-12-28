export type EnrollmentRole = 'OWNER' | 'INSTRUCTOR' | 'ASSISTANT' | 'STUDENT';

/** One course of the signed-in person (GET /api/auth/me). */
export interface MyCourseDto {
  id: number; code: string; name: string; term: string; language: string; role: EnrollmentRole;
  attendanceEnabled: boolean; poolEnabled: boolean; archived: boolean;
}
/** GET /api/auth/me. `staff`: staff of at least one course, or a system admin. */
export interface MeDto {
  id: number; fullName: string; email: string | null; studentNo: string | null; nickname: string;
  username: string | null; systemAdmin: boolean; staff: boolean; courses: MyCourseDto[];
  /** Set while a staff member looks at the course as this student (read-only). */
  viewAs?: { courseId: number; actorName: string } | null;
}
/** @deprecated use MeDto */
export type AuthUser = MeDto;
export interface ApiError { code: string; message: string; details?: Record<string, unknown>; }
export interface LinkRequestResult { ok: boolean; onRoster: boolean; }

export interface CourseDto {
  id: number; code: string; name: string; term: string; language: string;
  attendanceEnabled: boolean; poolEnabled: boolean; questionsPerChapter: number; askAiPerDay: number;
  aiContext: string | null; archived: boolean; archivedAt: string | null; createdAt: string;
  rosterCount: number; myRole: EnrollmentRole | null; staff: boolean; owner: boolean;
}
export interface CourseRequest {
  code?: string; name?: string; term?: string; language?: string; attendanceEnabled?: boolean; poolEnabled?: boolean;
  questionsPerChapter?: number; askAiPerDay?: number; aiContext?: string;
}
/** personId / email are set on rows from GET /roster; exam screens also build rows from results. */
export interface RosterEntryDto { personId?: number; studentNo: string; fullName: string; email?: string | null; }
export interface RosterImportResult {
  imported: number; created?: number; updated?: number; reactivated?: number; removed?: number;
  skipped: number; errors: { line: number; message: string }[];
}
export interface StaffMemberDto { personId: number; fullName: string; email: string | null; nickname: string; role: EnrollmentRole; }
export interface PersonDto {
  id: number; fullName: string; email: string | null; studentNo: string | null; username: string | null;
  nickname: string; systemAdmin: boolean; active: boolean; deleted: boolean; hasPassword: boolean;
  createdAt: string; lastLoginAt: string | null;
}
export interface PersonRequest {
  fullName?: string; email?: string; studentNo?: string; username?: string; password?: string;
  active?: boolean; systemAdmin?: boolean;
}
/** Staff only (GET /api/courses/:id/students/:personId): one session row of a student's attendance. */
export type StudentAttendanceState = 'PRESENT' | 'PENDING' | 'REJECTED' | 'EXCUSED' | 'ABSENT';
export interface SessionAttendanceDto {
  sessionId: number; title: string; date: string; sessionStatus: string; state: StudentAttendanceState;
  source: 'CHECKIN' | 'MANUAL' | null; flags: string[]; teacherNote: string | null; checkedInAt: string | null;
}
export interface StaffStudentDto {
  personId: number; studentNo: string | null; fullName: string; email: string | null; nickname: string;
  active: boolean; lastLoginAt: string | null; attendance: SessionAttendanceDto[];
}
export interface MyResultDto { examId: number; title: string; examDate: string | null; points: number; maxPoints: number; }
/** A chapter topic as the camelCase endpoints send it (exam questions, my results). Pool endpoints: pool.models.ts. */
export interface TopicDto {
  id: number; chapterId: number; chapterNumber: number; chapterTitle?: string | null; number: number;
  titleEn: string | null; titleTr: string | null;
}
export interface MyResultQuestionDto {
  position: number; text: string | null; type: QuestionType; myAnswer: string | null; correctChoice: string | null;
  /** Number printed on the paper ("4", "3a"); absent on older servers (then the position). */
  label?: string | null;
  /** Rich content shown instead of `text` when present (sanitized on display). */
  html?: string | null;
  /** One character per option ("ABCD", "DY"); absent = A.. of the options/counts. */
  choiceLabels?: string | null;
  groupId?: number | null;
  /** null: not a choice question (or not graded as right/wrong). */
  correct: boolean | null; points: number | null; maxPoints: number; topics?: TopicDto[];
  options?: ExamOptionDto[]; explanation?: string | null;
  /** Class statistics of this question; absent = none. */
  stats?: MyResultQuestionStatsDto | null;
}
export interface MyResultQuestionStatsDto {
  answered: number;
  /** 0..1, or null when not computable. */
  correctShare: number | null;
  averagePoints: number | null;
  /** CHOICE: letter → count plus "blank"; {} otherwise. */
  choiceCounts: Record<string, number> | null;
}
export interface MyResultStatsDto { participants: number; average: number | null; median: number | null; maxPoints: number; }
export interface ReviewTopicDto { topic: TopicDto; missed: number; total: number; }
/** GET /api/courses/{id}/my-results/{examId} (published exams only; 404 otherwise). */
export interface MyResultDetailDto extends MyResultDto {
  questions: MyResultQuestionDto[]; reviewTopics: ReviewTopicDto[];
  /** Class statistics; absent = none. */
  stats?: MyResultStatsDto | null;
  /** Question groups (shared stems) of the exam; absent on older servers. */
  groups?: ExamGroupDto[];
}

export interface ClassroomDto { id: number; name: string; latitude?: number; longitude?: number; radiusM?: number; bleBeaconId?: string; hasBleKey: boolean; }
export interface BleKeyResult { beaconId: string; keyHex: string; }

export interface SessionDto {
  id: number; code: string; courseId: number; courseCode: string; courseName: string;
  classroomId?: number; classroomName?: string; title: string; status: string;
  durationMinutes: number; refreshMs: number; requiredScans: number;
  maxSpanSlots: number; maxTokenAgeMs: number; latencyMarginMs: number;
  defaultLatencyThresholdMs: number; screenAreaRatioThreshold: number;
  geoMode: string; bleMode: string; frameCapture: boolean; selfieCapture: boolean;
  epochStartMs?: number; openedAt?: string; closesAt?: string; closedAt?: string;
  baselineLatencyMs?: number; baselineAreaRatioMax?: number;
  effectiveLatencyThresholdMs: number; effectiveAreaThreshold: number; thresholdSource: string;
  attendanceCount: number; flaggedPendingCount: number;
  joinUrl?: string; createdAt: string;
  /** List only: how many original sessions are behind a merged session (0: ordinary). */
  mergedCount?: number;
  /** Detail only: the session this one was merged into, and the originals behind a merged session. */
  mergedIntoId?: number | null; mergedFrom?: MergedPartDto[];
}
export interface MergedPartDto { id: number; title: string; openedAt?: string; attendanceCount: number; }

export interface DisplayConfigDto {
  sessionId: number; code: string; sessionKeyB64: string; epochStartMs: number;
  refreshMs: number; closesAt: string; joinUrl: string; qrBaseUrl: string;
  courseCode: string; title: string;
}

export interface AttendanceDto {
  id: number; studentNo: string; fullName: string; source: string; status: string;
  flags: string[]; teacherDecision: string; present: boolean; pending: boolean;
  /** Away with leave (izinli): neither present nor absent. */
  excused: boolean;
  minLatencyMs?: number; latencyThresholdMs?: number; thresholdSource?: string;
  areaRatioMax?: number; areaThreshold?: number;
  geoState: string; geoDistanceM?: number; geoAccuracyM?: number;
  clockRttMs?: number; bleVerified: boolean; hasFrame: boolean; hasSelfie: boolean;
  userAgent?: string; cameraLabel?: string; deviceHint?: string; teacherNote?: string;
  createdAt: string; decidedAt?: string;
}

export interface AttemptDto {
  studentNo: string; resultCode: string; deviceHint?: string;
  conflictStudentNo?: string; createdAt: string;
}
export interface BulkAttendanceResult { added: number; skipped: number; errors: string[]; notInRoster?: string[]; }

export interface CalibrationRunDto { id: number; label: string; minLatencyMs: number; maxAreaRatio: number; validScanCount: number; createdAt: string; }

export interface PublicSessionDto {
  code: string; courseCode: string; courseName: string; title: string; status: string;
  closesAt?: string; refreshMs: number; requiredScans: number;
  geoMode: string; bleMode: string; frameCapture: boolean; selfieCapture: boolean;
  privacyNotice?: string; studentNoPattern: string;
}

export interface CheckinStartResponse { attemptId: string; expiresAt: string; studentName?: string; }
export interface ScanResponse { valid: boolean; reason?: string; distinctValid: number; required: number; complete: boolean; }
export interface BleNonceResponse { nonce: string; expiresInMs: number; serviceUuid: string; nonceCharUuid: string; responseCharUuid: string; beaconName?: string; }
export interface BleVerifyResponse { verified: boolean; }
export interface CompleteResponse { result: string; studentNo: string; studentName?: string; recordedAt: string; }

export interface AttemptRejectedEvent {
  studentNo: string; code: string; deviceHint?: string; conflictStudentNo?: string; at: string;
}
export interface SessionSseEvent { status: string; closesAt?: string; attendanceCount: number; flaggedPendingCount: number; }

/* Exams (docs/11-EXAMS.md) */
export type QuestionType = 'CHOICE' | 'OPEN' | 'FREE';
export interface QuestionDto {
  id: number; position: number; type: QuestionType; text: string | null; topic: string | null;
  maxPoints: number; choiceCount: number | null; correctChoice: string | null; poolQuestionId?: number | null;
  /** Number printed on the paper: "4", or "3a" inside a group. Absent on older servers (then the position). */
  label?: string | null;
  /** One character per option as printed ("ABCD", "DY", "10"); absent = A.. of choiceCount. */
  choiceLabels?: string | null;
  /** Rich content (HTML) shown instead of `text` when present; sanitized on display. */
  html?: string | null;
  /** Group of sub-questions this question belongs to, and its label inside the group ("a"; null = by order). */
  groupId?: number | null;
  subLabel?: string | null;
  /** Explicitly linked chapter topics (editable). */
  topicIds?: number[];
  /** Effective topics: the explicit ones plus the linked pool question's (read-only). */
  topics?: TopicDto[];
  /** Option texts and rationales, ordered by letter; may be empty. */
  options?: ExamOptionDto[];
  explanation?: string | null;
}
/** One answer option of an exam question (CHOICE). */
export interface ExamOptionDto { letter: string; text: string | null; rationale: string | null; }
export interface QuestionRequest {
  id?: number | null; type: QuestionType; text?: string | null; topic?: string | null;
  maxPoints: number; choiceCount?: number | null; correctChoice?: string | null; topicIds?: number[];
  /** Preferred over choiceCount: one character per option ("ABCD", "DY"). */
  choiceLabels?: string | null;
  /** Absent = unchanged; present = replaces the set. */
  options?: ExamOptionDto[];
  /** Absent = unchanged. */
  explanation?: string | null;
  /** Absent = unchanged; "" clears. */
  html?: string | null;
  /** `ref` of a group in the same request; absent/null = not grouped. */
  groupRef?: string | null;
  subLabel?: string | null;
}
/** A group of sub-questions (shared stem). `position` is the number printed; `questionIds` in position order. */
export interface ExamGroupDto { id: number; position: number; label: string; text: string | null; html: string | null; questionIds: number[]; }
export interface ExamGroupRequest { id?: number | null; ref: string; text?: string | null; html?: string | null; }
export interface ExamDto {
  id: number; courseId: number; courseCode: string; courseName: string; title: string;
  examDate: string | null; forms?: number; seed?: number | null;
  totalPoints: number; resultCount: number; createdAt: string; questions: QuestionDto[];
  /** Students see their results (and the answer key) only when published. */
  published?: boolean;
  /** Question groups; absent on older servers. */
  groups?: ExamGroupDto[];
  /** Last "results published" mail to students and how many addresses it went to. */
  notifiedAt?: string | null; notifiedCount?: number | null;
}
export interface ExamNotifyRequest { message?: string | null; includeReport?: boolean; }
export interface ExamNotifyResult { sent: number; withoutEmail: number; results: number; notifiedAt: string; }
export interface ExamSummaryDto {
  id: number; courseId: number; title: string; examDate: string | null; questionCount: number;
  totalPoints: number; resultCount: number; averagePoints: number | null; createdAt: string; published?: boolean;
}
export interface ExamRequest { title: string; examDate?: string | null; questions: QuestionRequest[]; groups?: ExamGroupRequest[]; }
export interface ExamAnswerDto { questionId: number; answer: string | null; points: number | null; }
export interface ExamResultDto {
  id: number; personId?: number; studentNo: string; fullName: string; form?: string | null; note: string | null; totalPoints: number;
  gradedCount: number; complete: boolean; updatedAt: string; answers: ExamAnswerDto[];
}
export interface ExamResultRequest { fullName?: string | null; note?: string | null; answers: ExamAnswerDto[]; }
/** Unsaved answer-entry sheet kept on the server; `sheet` is the client's own draft object. */
export interface ExamDraftDto { studentNo: string; sheet: unknown; updatedAt: string; updatedBy: string; }
export interface ExamDraftSavedDto { studentNo: string; updatedAt: string; }

export interface QuestionAnalysisDto {
  questionId: number; position: number; label?: string | null; type: QuestionType; topic: string | null; maxPoints: number;
  gradedCount: number; averagePoints: number | null; successRate: number | null;
  /** CHOICE only; key "" counts blank answers. */
  choiceCounts: Record<string, number> | null;
}
export interface ExamTopicAnalysisDto { topic: string; questionCount: number; maxPoints: number; successRate: number | null; weakStudentCount: number; }
export interface ExamStudentAnalysisDto { studentNo: string; fullName: string; totalPoints: number; percent: number | null; complete: boolean; weakTopics: string[]; }
export interface ExamAnalysisDto {
  examId: number; totalPoints: number; resultCount: number;
  average: number | null; median: number | null; min: number | null; max: number | null;
  questions: QuestionAnalysisDto[]; topics: ExamTopicAnalysisDto[]; students: ExamStudentAnalysisDto[];
}

export interface WeakStudentDto { studentNo: string; fullName: string; successRate: number; }
export interface CourseTopicDto { topic: string; questionCount: number; successRate: number | null; weakStudents: WeakStudentDto[]; }
export interface CourseStudentDto { studentNo: string; fullName: string; examCount: number; percent: number | null; weakTopics: string[]; }
export interface CourseLearningDto { courseId: number; exams: ExamSummaryDto[]; topics: CourseTopicDto[]; students: CourseStudentDto[]; }
export interface StudentExamDto { examId: number; title: string; examDate: string | null; totalPoints: number; maxPoints: number; percent: number | null; complete: boolean; }
export interface StudentTopicDto { topic: string; questionCount: number; earnedPoints: number; maxPoints: number; successRate: number | null; }
export interface MissedQuestionDto {
  examId: number; examTitle: string; position: number; label?: string | null; topic: string | null; text: string | null;
  answer: string | null; correctChoice: string | null; points: number; maxPoints: number;
}
export interface StudentLearningDto {
  courseId: number; studentNo: string; fullName: string;
  exams: StudentExamDto[]; topics: StudentTopicDto[]; missedQuestions: MissedQuestionDto[];
}

/** Course memory: a staff note about the class, a topic, a student and/or an exam (all optional). */
export interface CourseNoteDto {
  id: number; courseId: number; topic: string | null; studentNo: string | null; fullName: string | null;
  examId: number | null; examTitle: string | null; body: string; authorName: string | null;
  createdAt: string; updatedAt: string;
}
/** Create or replace (PUT replaces all fields): blank topic / studentNo, null examId = not tied. */
export interface CourseNoteRequest { body: string; topic: string | null; studentNo: string | null; examId: number | null; }

/** Transfer analysis: this exam's questions paired with isomorphic questions of other exams of the course. */
export interface PairRequest { questionId: number; pairedQuestionId: number | null; recognitionChoice: string | null; }
export interface PairsRequest { pairs: PairRequest[]; }
export interface CandidateQuestionDto { id: number; label: string; topic: string | null; correctChoice: string | null; text: string | null; }
export interface CandidateExamDto { examId: number; title: string; examDate: string | null; questions: CandidateQuestionDto[]; }
export type TransferBand = 'TRANSFER' | 'PARTIAL' | 'RECOGNITION';
/** Rates 0-1. pairedRate / rateSameStudents: students who answered both; drop = pairedRate − rateSameStudents. */
export interface TransferQuestionDto {
  questionId: number; position: number; label: string; topic: string | null; correctChoice: string | null;
  pairedQuestionId: number | null; pairedExamId: number | null; pairedExamTitle: string | null;
  pairedLabel: string | null; pairedCorrectChoice: string | null; recognitionChoice: string | null;
  answered: number; rate: number | null; sameStudents: number; rateSameStudents: number | null;
  pairedRate: number | null; pairedRateAll: number | null; drop: number | null; dropFlag: boolean;
  recognitionCount: number | null; recognitionShare: number | null; recognitionFlag: boolean;
  /** Key "" counts blanks. */
  choiceCounts: Record<string, number> | null;
}
/** recognitionChoices: "4-C" = printed question label and the recognition option chosen. */
export interface TransferStudentDto {
  studentNo: string; fullName: string; percent: number | null; earlierPercent: number | null;
  thisRate: number | null; pairedRate: number | null; drop: number | null; recognitionChoices: string[]; flagged: boolean;
}
export interface TransferDto {
  examId: number; title: string; participants: number; pairedQuestions: number;
  average: number | null; earlierAverage: number | null; band: TransferBand | null;
  recognitionPicks: number | null; recognitionOpportunities: number | null; recognitionShare: number | null;
  studentsWithRecognition: number;
  questions: TransferQuestionDto[]; students: TransferStudentDto[]; candidates: CandidateExamDto[];
  thresholds: Record<string, number>;
}
