package com.armikom.sis.core.auth;

import java.security.Principal;

/**
 * The signed-in person, as stored in Spring Security's {@code Authentication#getPrincipal()}.
 * Obtain it with {@link CourseAccess#currentPerson()} (or {@code @AuthenticationPrincipal SisPrincipal p}).
 * {@code viewAs} is set while a staff member looks at SIS as this student: read-only and limited to one course.
 */
public record SisPrincipal(long personId, String fullName, String email, String studentNo, String nickname,
                           boolean systemAdmin, ViewAs viewAs) implements Principal {

    /** Who is really signed in, and the only course they may see as the student. */
    public record ViewAs(long courseId, long actorId, String actorName) {}

    public SisPrincipal(long personId, String fullName, String email, String studentNo, String nickname,
                        boolean systemAdmin) {
        this(personId, fullName, email, studentNo, nickname, systemAdmin, null);
    }

    /** False only while viewing as a student, for every course but the one the view was opened from. */
    public boolean maySeeCourse(long courseId) {
        return viewAs == null || viewAs.courseId() == courseId;
    }

    @Override
    public String getName() {
        return String.valueOf(personId);
    }
}
