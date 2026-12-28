package com.armikom.sis.session;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.time.Instant;
import java.util.Collection;
import java.util.List;
import java.util.Optional;

public interface ClassSessionRepository extends JpaRepository<ClassSession, Long> {
    Optional<ClassSession> findByCodeAndStatus(String code, SessionStatus status);
    /** Codes are only unique among DRAFT/OPEN sessions, so several CLOSED ones may share a code. */
    Optional<ClassSession> findFirstByCodeAndStatusOrderByClosedAtDesc(String code, SessionStatus status);
    List<ClassSession> findByCourseId(long courseId);
    List<ClassSession> findByStatus(SessionStatus status);
    List<ClassSession> findByStatusAndClosesAtLessThanEqual(SessionStatus status, Instant now);
    List<ClassSession> findByStatusAndClosedAtBefore(SessionStatus status, Instant cutoff);
    boolean existsByCodeAndStatusIn(String code, List<SessionStatus> statuses);
    boolean existsByCourseId(long courseId);
    boolean existsByClassroomId(long classroomId);

    boolean existsByMergedIntoId(long mergedIntoId);
    List<ClassSession> findByMergedIntoIdOrderByOpenedAt(long mergedIntoId);

    @Modifying(clearAutomatically = true, flushAutomatically = true)
    @Query("update ClassSession s set s.mergedIntoId = :target where s.id in :ids and s.mergedIntoId is null")
    int markMerged(@Param("ids") Collection<Long> ids, @Param("target") long target);

    @Modifying(clearAutomatically = true, flushAutomatically = true)
    @Query("update ClassSession s set s.mergedIntoId = null where s.mergedIntoId = :target")
    int clearMerged(@Param("target") long target);
}
