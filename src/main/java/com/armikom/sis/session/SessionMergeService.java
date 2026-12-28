package com.armikom.sis.session;

import com.armikom.sis.attendance.Attendance;
import com.armikom.sis.attendance.AttendanceRepository;
import com.armikom.sis.attendance.AttendanceStatus;
import com.armikom.sis.attendance.TeacherDecision;
import com.armikom.sis.checkin.CheckinAttemptRepository;
import com.armikom.sis.common.ApiException;
import com.armikom.sis.common.ErrorCode;
import com.armikom.sis.decision.Flag;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.Instant;
import java.util.Collection;
import java.util.Comparator;
import java.util.EnumSet;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Set;

/**
 * Merges closed sessions of one course that were really a single attendance. The result is a new session holding a
 * copy of each student's best record; the originals are untouched and hidden, so {@link #unmerge} can bring them back.
 */
@Service
public class SessionMergeService {

    private static final Logger log = LoggerFactory.getLogger(SessionMergeService.class);
    static final int MAX_PARTS = 10;

    private final SessionService sessions;
    private final ClassSessionRepository sessionRepo;
    private final AttendanceRepository attendanceRepo;
    private final CheckinAttemptRepository attemptRepo;
    private final SessionCodeGenerator codeGen;

    public SessionMergeService(SessionService sessions, ClassSessionRepository sessionRepo,
                               AttendanceRepository attendanceRepo, CheckinAttemptRepository attemptRepo,
                               SessionCodeGenerator codeGen) {
        this.sessions = sessions;
        this.sessionRepo = sessionRepo;
        this.attendanceRepo = attendanceRepo;
        this.attemptRepo = attemptRepo;
        this.codeGen = codeGen;
    }

    @Transactional
    public ClassSession merge(Collection<Long> sessionIds) {
        Set<Long> ids = new HashSet<>(sessionIds == null ? List.of() : sessionIds);
        ids.remove(null);
        if (ids.size() < 2 || ids.size() > MAX_PARTS) throw new ApiException(ErrorCode.MERGE_INVALID);
        List<ClassSession> parts = ids.stream().map(sessions::get)   // checks the staff role of each course
                .sorted(Comparator.comparing(SessionMergeService::startOf).thenComparing(ClassSession::getId))
                .toList();
        long courseId = parts.getFirst().getCourse().getId();
        for (ClassSession p : parts) {
            if (p.getCourse().getId() != courseId || p.getStatus() != SessionStatus.CLOSED
                    || p.getMergedIntoId() != null || sessionRepo.existsByMergedIntoId(p.getId())) {
                throw new ApiException(ErrorCode.MERGE_INVALID);
            }
        }

        ClassSession merged = sessionRepo.saveAndFlush(newSession(parts));
        // Conditional update: of two concurrent merges of the same session only one gets through.
        if (sessionRepo.markMerged(ids, merged.getId()) != ids.size()) throw new ApiException(ErrorCode.CONFLICT);

        List<Attendance> all = parts.stream()
                .flatMap(p -> attendanceRepo.findBySession_IdOrderByCreatedAtDesc(p.getId()).stream()).toList();
        Set<String> sharedDevices = sharedDevices(all);
        Map<Long, Attendance> best = new LinkedHashMap<>();
        for (Attendance a : all) best.merge(a.getPersonId(), a, SessionMergeService::better);
        for (Attendance a : best.values()) {
            Attendance copy = a.copyInto(merged);
            if (copy.getDeviceId() != null && sharedDevices.contains(copy.getDeviceId())) flagShared(copy);
            attendanceRepo.save(copy);
        }
        attendanceRepo.flush();
        log.info("Merged sessions {} into id={} ({} records)", ids, merged.getId(), best.size());
        return merged;
    }

    /** Deletes the merged session (with its copies) and shows the original sessions again. Returns the originals. */
    @Transactional
    public List<ClassSession> unmerge(long id) {
        ClassSession merged = sessions.get(id);
        List<Long> parts = sessionRepo.findByMergedIntoIdOrderByOpenedAt(id).stream().map(ClassSession::getId).toList();
        if (parts.isEmpty()) throw new ApiException(ErrorCode.CONFLICT);
        // Check-ins made after reopening the merged session exist nowhere else.
        if (merged.getStatus() != SessionStatus.CLOSED || attemptRepo.existsBySession_Id(id)) {
            throw new ApiException(ErrorCode.UNMERGE_BLOCKED);
        }
        sessionRepo.clearMerged(id);
        sessionRepo.deleteById(id);   // attendance copies go with it (ON DELETE CASCADE)
        sessionRepo.flush();
        log.info("Unmerged session id={} back into {}", id, parts);
        return sessionRepo.findAllById(parts);
    }

    /** Settings come from the first session; times span all of them. */
    private ClassSession newSession(List<ClassSession> parts) {
        ClassSession first = parts.getFirst();
        Instant created = parts.stream().map(ClassSession::getCreatedAt).min(Comparator.naturalOrder()).orElseThrow();
        Instant closed = parts.stream().map(ClassSession::getClosedAt).filter(Objects::nonNull)
                .max(Comparator.naturalOrder()).orElseThrow();
        ClassSession s = new ClassSession(first.getCourse(), first.getTitle(), codeGen.generate(), created);
        s.setClassroom(first.getClassroom());
        s.setDurationMinutes(first.getDurationMinutes());
        s.setRefreshMs(first.getRefreshMs());
        s.setRequiredScans(first.getRequiredScans());
        s.setMaxSpanSlots(first.getMaxSpanSlots());
        s.setMaxTokenAgeMs(first.getMaxTokenAgeMs());
        s.setLatencyMarginMs(first.getLatencyMarginMs());
        s.setDefaultLatencyThresholdMs(first.getDefaultLatencyThresholdMs());
        s.setScreenAreaRatioThreshold(first.getScreenAreaRatioThreshold());
        s.setBaselineLatencyMs(first.getBaselineLatencyMs());
        s.setBaselineAreaRatioMax(first.getBaselineAreaRatioMax());
        s.setGeoMode(first.getGeoMode());
        s.setBleMode(first.getBleMode());
        s.setFrameCapture(first.isFrameCapture());
        s.setSelfieCapture(first.isSelfieCapture());
        s.setEpochStartMs(first.getEpochStartMs());
        s.setOpenedAt(startOf(first));
        s.setClosesAt(closed);
        s.setClosedAt(closed);
        s.setStatus(SessionStatus.CLOSED);
        return s;
    }

    private static Instant startOf(ClassSession s) {
        return s.getOpenedAt() != null ? s.getOpenedAt() : s.getCreatedAt();
    }

    /** Present in any session is present; then excused, waiting for a decision, rejected. Ties: the earlier record. */
    static Attendance better(Attendance a, Attendance b) {
        int d = rank(a) - rank(b);
        if (d != 0) return d > 0 ? a : b;
        return b.getCreatedAt().isBefore(a.getCreatedAt()) ? b : a;
    }

    private static int rank(Attendance a) {
        if (a.getTeacherDecision() == TeacherDecision.APPROVED) return 4;
        if (a.isPresent()) return 3;
        if (a.isExcused()) return 2;
        return a.isPending() ? 1 : 0;
    }

    /** Phones that checked in different students in different sessions: in one session this is not possible. */
    private static Set<String> sharedDevices(List<Attendance> all) {
        Map<String, Long> owner = new HashMap<>();
        Set<String> shared = new HashSet<>();
        for (Attendance a : all) {
            if (a.getDeviceId() == null) continue;
            Long other = owner.putIfAbsent(a.getDeviceId(), a.getPersonId());
            if (other != null && !other.equals(a.getPersonId())) shared.add(a.getDeviceId());
        }
        return shared;
    }

    /** Same rule as a blocked second check-in from one phone: an undecided record waits for the instructor. */
    private static void flagShared(Attendance a) {
        Set<Flag> flags = a.getFlags().isEmpty() ? EnumSet.noneOf(Flag.class) : EnumSet.copyOf(a.getFlags());
        flags.add(Flag.DEVICE_SHARED);
        a.setFlags(flags);
        if (a.getTeacherDecision() == TeacherDecision.NONE) a.setStatus(AttendanceStatus.FLAGGED);
    }
}
