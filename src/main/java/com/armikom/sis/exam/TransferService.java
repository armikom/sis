package com.armikom.sis.exam;

import com.armikom.sis.common.ApiException;
import com.armikom.sis.common.ErrorCode;
import com.armikom.sis.exam.ExamMath.Tally;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.*;
import java.util.function.Function;
import java.util.stream.Collectors;

/**
 * Transfer analysis: an exam whose questions are paired with isomorphic questions of earlier exams (same concept,
 * new scenario). Compares each question with its pair on the same students, counts the "recognition" option (the
 * one repeating the earlier answer) and lists students who did well before but not now. Computed in memory.
 */
@Service
public class TransferService {

    /** A drop of more than this (rate, 0-1) on the same students marks the question. */
    public static final double DROP_FLAG = 0.15;
    /** More than this share of students choosing the recognition option marks it. */
    public static final double RECOGNITION_FLAG = 0.10;
    /** Student flag: at least this on the earlier exams ... */
    public static final double STUDENT_HIGH = 0.90;
    /** ... and below this on this exam, or at least this many recognition options chosen. */
    public static final double STUDENT_LOW = 0.55;
    public static final int STUDENT_RECOGNITION = 2;

    public record PairRequest(Long questionId, Long pairedQuestionId, String recognitionChoice) {}

    public record PairsRequest(List<PairRequest> pairs) {}

    /** A question of an earlier exam that can be chosen as a pair. */
    public record CandidateQuestionDto(long id, String label, String topic, String correctChoice, String text) {}

    public record CandidateExamDto(long examId, String title, LocalDate examDate, List<CandidateQuestionDto> questions) {}

    /**
     * Rates are 0-1. {@code pairedRate}: the pair on the students who answered both; {@code pairedRateAll}: the pair
     * on everyone who answered it; {@code drop} = pairedRate − rateSameStudents.
     */
    public record TransferQuestionDto(long questionId, int position, String label, String topic, String correctChoice,
                                      Long pairedQuestionId, Long pairedExamId, String pairedExamTitle,
                                      String pairedLabel, String pairedCorrectChoice, String recognitionChoice,
                                      int answered, Double rate, int sameStudents, Double rateSameStudents,
                                      Double pairedRate, Double pairedRateAll, Double drop, boolean dropFlag,
                                      Integer recognitionCount, Double recognitionShare, boolean recognitionFlag,
                                      Map<String, Integer> choiceCounts) {}

    /**
     * {@code percent}: total on this exam; {@code earlierPercent}: total on the exams the pairs come from;
     * {@code pairedRate}/{@code thisRate}: only the paired questions; {@code recognitionChoices}: e.g. "4-C".
     */
    public record TransferStudentDto(String studentNo, String fullName, Double percent, Double earlierPercent,
                                     Double thisRate, Double pairedRate, Double drop, List<String> recognitionChoices,
                                     boolean flagged) {}

    /**
     * {@code band}: TRANSFER (average ≥ 85%), PARTIAL (70-85%), RECOGNITION (< 70%), null without pairs or results.
     */
    public record TransferDto(long examId, String title, int participants, int pairedQuestions, Double average,
                              Double earlierAverage, String band, Integer recognitionPicks,
                              Integer recognitionOpportunities, Double recognitionShare, int studentsWithRecognition,
                              List<TransferQuestionDto> questions, List<TransferStudentDto> students,
                              List<CandidateExamDto> candidates, Map<String, Double> thresholds) {}

    private final ExamQueries queries;
    private final ExamQuestionRepository questionRepo;

    public TransferService(ExamQueries queries, ExamQuestionRepository questionRepo) {
        this.queries = queries;
        this.questionRepo = questionRepo;
    }

    // ---- pairing -------------------------------------------------------------------------------

    /** Sets the pair of each listed question (null pairedQuestionId clears it); other questions keep theirs. */
    @Transactional
    public TransferDto setPairs(long examId, PairsRequest req) {
        Exam exam = queries.requireExam(examId);
        if (req == null || req.pairs() == null) throw new ApiException(ErrorCode.VALIDATION_ERROR);
        Map<Long, ExamQuestion> own = questionRepo.findByExamId(examId).stream()
                .collect(Collectors.toMap(ExamQuestion::getId, Function.identity()));
        long courseId = exam.getCourse().getId();
        Set<Long> seen = new HashSet<>();
        for (PairRequest p : req.pairs()) {
            if (p == null || p.questionId() == null || !seen.add(p.questionId())) {
                throw new ApiException(ErrorCode.VALIDATION_ERROR, Map.of("pairs", "Her soru bir kez gönderilmeli"));
            }
            ExamQuestion q = own.get(p.questionId());
            if (q == null) {
                throw new ApiException(ErrorCode.VALIDATION_ERROR, Map.of("questionId", "Soru bu sınavda değil"));
            }
            if (p.pairedQuestionId() == null) {
                q.setPairedQuestionId(null);
                q.setRecognitionChoice(null);
                continue;
            }
            ExamQuestion other = questionRepo.findById(p.pairedQuestionId()).orElseThrow(() ->
                    new ApiException(ErrorCode.VALIDATION_ERROR, Map.of("pairedQuestionId", "Eş soru bulunamadı")));
            if (other.getExam().getId() == examId || other.getExam().getCourse().getId() != courseId) {
                throw new ApiException(ErrorCode.VALIDATION_ERROR,
                        Map.of("pairedQuestionId", "Eş soru aynı dersin başka bir sınavından olmalı"));
            }
            String rc = p.recognitionChoice() == null ? "" : p.recognitionChoice().trim().toUpperCase(Locale.ROOT);
            if (!rc.isEmpty()) {
                String labels = q.labels();
                if (labels == null || rc.length() != 1 || labels.indexOf(rc.charAt(0)) < 0
                        || rc.equals(q.getCorrectChoice())) {
                    throw new ApiException(ErrorCode.VALIDATION_ERROR,
                            Map.of("recognitionChoice", "Sorunun yanlış şıklarından biri olmalı"));
                }
            }
            q.setPairedQuestionId(other.getId());
            q.setRecognitionChoice(rc.isEmpty() ? null : rc);
        }
        return analyse(exam);
    }

    // ---- analysis ------------------------------------------------------------------------------

    @Transactional(readOnly = true)
    public TransferDto transfer(long examId) {
        return analyse(queries.requireExam(examId));
    }

    private TransferDto analyse(Exam exam) {
        long courseId = exam.getCourse().getId();
        List<Exam> exams = queries.examsOfCourse(courseId);
        ExamQueries.Snapshot data = queries.load(exams);

        Map<Long, ExamQuestion> questionById = new HashMap<>();
        Map<Long, Exam> examById = new HashMap<>();
        Map<Long, Map<Long, String>> labelsByExam = new HashMap<>();
        for (Exam e : exams) {
            examById.put(e.getId(), e);
            labelsByExam.put(e.getId(), ExamLabels.labels(data.questions(e)));
            for (ExamQuestion q : data.questions(e)) questionById.put(q.getId(), q);
        }
        // answers: question id -> student no -> answer
        Map<Long, Map<String, ExamAnswer>> answers = new HashMap<>();
        // exam id -> student no -> result answers
        Map<Long, Map<String, List<ExamAnswer>>> sheets = new HashMap<>();
        Map<String, String> names = new HashMap<>();
        for (Exam e : exams) {
            Map<String, List<ExamAnswer>> byStudent = new HashMap<>();
            for (ExamResult r : data.results(e)) {
                List<ExamAnswer> as = data.answers(r);
                byStudent.put(r.getStudentNo(), as);
                if (e.getId().equals(exam.getId()) || !names.containsKey(r.getStudentNo())) {
                    names.put(r.getStudentNo(), r.getFullName());
                }
                for (ExamAnswer a : as) {
                    answers.computeIfAbsent(a.getQuestion().getId(), x -> new HashMap<>()).put(r.getStudentNo(), a);
                }
            }
            sheets.put(e.getId(), byStudent);
        }

        List<ExamQuestion> questions = data.questions(exam);
        Map<Long, String> labels = labelsByExam.get(exam.getId());
        Map<String, List<ExamAnswer>> thisSheets = sheets.getOrDefault(exam.getId(), Map.of());
        int participants = thisSheets.size();

        List<TransferQuestionDto> questionDtos = new ArrayList<>();
        int recognitionPicks = 0, recognitionOpportunities = 0;
        Set<Long> sourceExams = new LinkedHashSet<>();
        Map<String, Tally> studentThis = new HashMap<>(), studentPaired = new HashMap<>();
        Map<String, List<String>> studentRecognition = new HashMap<>();
        int paired = 0;

        for (ExamQuestion q : questions) {
            Map<String, ExamAnswer> mine = answers.getOrDefault(q.getId(), Map.of());
            Tally all = new Tally();
            Map<String, Integer> counts = null;
            if (q.labels() != null) {
                counts = new LinkedHashMap<>();
                for (char c : q.labels().toCharArray()) counts.put(String.valueOf(c), 0);
            }
            for (ExamAnswer a : mine.values()) {
                if (counts != null) counts.merge(a.getAnswerText() == null ? "" : a.getAnswerText(), 1, Integer::sum);
                if (a.getPoints() != null) all.add(a.getPoints(), q.getMaxPoints());
            }
            if (counts != null) {
                Integer blanks = counts.remove("");
                counts.put("", blanks == null ? 0 : blanks);
            }
            ExamQuestion other = q.getPairedQuestionId() == null ? null : questionById.get(q.getPairedQuestionId());
            if (other == null) {
                questionDtos.add(new TransferQuestionDto(q.getId(), q.getPosition(), labels.get(q.getId()),
                        q.getTopic(), q.getCorrectChoice(), null, null, null, null, null, null, all.count(),
                        all.rate(), 0, null, null, null, null, false, null, null, false, counts));
                continue;
            }
            paired++;
            Exam otherExam = examById.get(other.getExam().getId());
            sourceExams.add(otherExam.getId());
            Map<String, ExamAnswer> theirs = answers.getOrDefault(other.getId(), Map.of());
            Tally same = new Tally(), pairSame = new Tally(), pairAll = new Tally();
            for (ExamAnswer a : theirs.values()) {
                if (a.getPoints() != null) pairAll.add(a.getPoints(), other.getMaxPoints());
            }
            for (Map.Entry<String, ExamAnswer> e : mine.entrySet()) {
                ExamAnswer a = e.getValue(), b = theirs.get(e.getKey());
                if (a.getPoints() == null || b == null || b.getPoints() == null) continue;
                same.add(a.getPoints(), q.getMaxPoints());
                pairSame.add(b.getPoints(), other.getMaxPoints());
                studentThis.computeIfAbsent(e.getKey(), x -> new Tally()).add(a.getPoints(), q.getMaxPoints());
                studentPaired.computeIfAbsent(e.getKey(), x -> new Tally()).add(b.getPoints(), other.getMaxPoints());
            }
            Integer recCount = null;
            Double recShare = null;
            String rc = q.getRecognitionChoice();
            if (rc != null) {
                int n = 0;
                for (Map.Entry<String, ExamAnswer> e : mine.entrySet()) {
                    if (rc.equals(e.getValue().getAnswerText())) {
                        n++;
                        studentRecognition.computeIfAbsent(e.getKey(), x -> new ArrayList<>())
                                .add(labels.get(q.getId()) + "-" + rc);
                    }
                }
                recCount = n;
                recShare = mine.isEmpty() ? null : (double) n / mine.size();
                recognitionPicks += n;
                recognitionOpportunities += mine.size();
            }
            Double drop = same.rate() == null || pairSame.rate() == null ? null : pairSame.rate() - same.rate();
            questionDtos.add(new TransferQuestionDto(q.getId(), q.getPosition(), labels.get(q.getId()), q.getTopic(),
                    q.getCorrectChoice(), other.getId(), otherExam.getId(), otherExam.getTitle(),
                    labelsByExam.get(otherExam.getId()).get(other.getId()), other.getCorrectChoice(), rc,
                    all.count(), all.rate(), same.count(), same.rate(), pairSame.rate(), pairAll.rate(), drop,
                    drop != null && drop > DROP_FLAG, recCount, recShare,
                    recShare != null && recShare > RECOGNITION_FLAG, counts));
        }

        BigDecimal examMax = ExamQueries.examTotal(questions);
        List<TransferStudentDto> students = new ArrayList<>();
        List<Double> percents = new ArrayList<>(), earlier = new ArrayList<>();
        for (Map.Entry<String, List<ExamAnswer>> e : thisSheets.entrySet()) {
            String no = e.getKey();
            Double percent = ExamMath.rate(ExamQueries.resultTotal(e.getValue()), examMax);
            BigDecimal earned = BigDecimal.ZERO, max = BigDecimal.ZERO;
            boolean any = false;
            for (Long src : sourceExams) {
                List<ExamAnswer> s = sheets.getOrDefault(src, Map.of()).get(no);
                if (s == null) continue;
                any = true;
                earned = earned.add(ExamQueries.resultTotal(s));
                max = max.add(ExamQueries.examTotal(data.questions(examById.get(src))));
            }
            Double earlierPercent = any ? ExamMath.rate(earned, max) : null;
            if (percent != null) percents.add(percent);
            if (earlierPercent != null) earlier.add(earlierPercent);
            Tally t = studentThis.get(no), p = studentPaired.get(no);
            Double thisRate = t == null ? null : t.rate(), pairedRate = p == null ? null : p.rate();
            List<String> rec = studentRecognition.getOrDefault(no, List.of());
            boolean flagged = (earlierPercent != null && percent != null && earlierPercent >= STUDENT_HIGH
                    && percent < STUDENT_LOW) || rec.size() >= STUDENT_RECOGNITION;
            students.add(new TransferStudentDto(no, names.getOrDefault(no, ""), percent, earlierPercent, thisRate,
                    pairedRate, thisRate == null || pairedRate == null ? null : pairedRate - thisRate, rec, flagged));
        }
        students.sort(Comparator.comparing(TransferStudentDto::flagged).reversed()
                .thenComparing(TransferStudentDto::drop, Comparator.nullsLast(Comparator.reverseOrder()))
                .thenComparing(TransferStudentDto::studentNo));

        Double average = percents.isEmpty() ? null : percents.stream().mapToDouble(d -> d).average().orElse(0);
        Double earlierAverage = earlier.isEmpty() ? null : earlier.stream().mapToDouble(d -> d).average().orElse(0);
        String band = paired == 0 || average == null ? null
                : average >= 0.85 ? "TRANSFER" : average >= 0.70 ? "PARTIAL" : "RECOGNITION";

        List<CandidateExamDto> candidates = new ArrayList<>();
        for (Exam e : exams) {
            if (e.getId().equals(exam.getId())) continue;
            Map<Long, String> l = labelsByExam.get(e.getId());
            candidates.add(new CandidateExamDto(e.getId(), e.getTitle(), e.getExamDate(), data.questions(e).stream()
                    .map(q -> new CandidateQuestionDto(q.getId(), l.get(q.getId()), q.getTopic(), q.getCorrectChoice(),
                            preview(q.getText())))
                    .toList()));
        }
        Map<String, Double> thresholds = new LinkedHashMap<>();
        thresholds.put("drop", DROP_FLAG);
        thresholds.put("recognition", RECOGNITION_FLAG);
        thresholds.put("studentHigh", STUDENT_HIGH);
        thresholds.put("studentLow", STUDENT_LOW);
        thresholds.put("studentRecognition", (double) STUDENT_RECOGNITION);

        return new TransferDto(exam.getId(), exam.getTitle(), participants, paired, average, earlierAverage, band,
                recognitionOpportunities == 0 ? null : recognitionPicks,
                recognitionOpportunities == 0 ? null : recognitionOpportunities,
                recognitionOpportunities == 0 ? null : (double) recognitionPicks / recognitionOpportunities,
                (int) studentRecognition.values().stream().filter(l -> !l.isEmpty()).count(),
                questionDtos, students, candidates, thresholds);
    }

    private static String preview(String text) {
        if (text == null) return null;
        String t = text.replaceAll("\\s+", " ").trim();
        return t.length() <= 160 ? t : t.substring(0, 157) + "...";
    }
}
