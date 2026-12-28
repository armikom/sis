package com.armikom.sis.core.auth;

import com.armikom.sis.common.ApiException;
import com.armikom.sis.common.ErrorCode;
import com.armikom.sis.core.course.Enrollment;
import com.armikom.sis.core.course.EnrollmentRepository;
import com.armikom.sis.core.person.Person;
import com.armikom.sis.core.person.PersonRepository;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import jakarta.validation.Valid;
import jakarta.validation.constraints.NotBlank;
import org.springframework.http.HttpStatus;
import org.springframework.security.web.csrf.CsrfToken;
import org.springframework.web.bind.annotation.*;

import java.util.List;

@RestController
@RequestMapping("/api/auth")
public class AuthController {

    private final AuthService auth;
    private final UserSessionService sessions;
    private final CourseAccess access;
    private final PersonRepository personRepo;
    private final EnrollmentRepository enrollmentRepo;

    public AuthController(AuthService auth, UserSessionService sessions, CourseAccess access,
                          PersonRepository personRepo, EnrollmentRepository enrollmentRepo) {
        this.auth = auth;
        this.sessions = sessions;
        this.access = access;
        this.personRepo = personRepo;
        this.enrollmentRepo = enrollmentRepo;
    }

    public record LoginRequest(@NotBlank String username, @NotBlank String password) {}
    public record LinkRequest(String email) {}
    public record LinkResponse(boolean ok, boolean onRoster) {}
    public record VerifyRequest(String token) {}

    /** One course of the signed-in person with their role in it. */
    public record MyCourseDto(long id, String code, String name, String term, String language, String role,
                              boolean attendanceEnabled, boolean poolEnabled, boolean archived) {
        static MyCourseDto from(Enrollment e) {
            var c = e.getCourse();
            return new MyCourseDto(c.getId(), c.getCode(), c.getName(), c.getTerm(), c.getLanguage(),
                    e.getRole().name(), c.isAttendanceEnabled(), c.isPoolEnabled(), c.isArchived());
        }
    }

    public record ViewAsRequest(long courseId, long personId) {}

    /** Set while a staff member ({@code actorName}) looks at the course as this student. */
    public record ViewAsDto(long courseId, String actorName) {}

    /** {@code staff}: staff of at least one course, or a system admin. {@code viewAs}: null for a normal session. */
    public record MeDto(long id, String fullName, String email, String studentNo, String nickname, String username,
                        boolean systemAdmin, boolean staff, List<MyCourseDto> courses,
                        ViewAsDto viewAs) {}

    @GetMapping("/csrf")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void csrf(CsrfToken csrfToken) {
        // Loading the deferred token makes the repository write the XSRF-TOKEN cookie.
        csrfToken.getToken();
    }

    @PostMapping("/login")
    public MeDto login(@Valid @RequestBody LoginRequest req, HttpServletResponse response) {
        long personId = auth.checkPassword(req.username(), req.password())
                .orElseThrow(() -> new ApiException(ErrorCode.UNAUTHORIZED));
        sessions.start(personId, response);
        return me(personId);
    }

    @PostMapping("/request")
    public LinkResponse request(@RequestBody LinkRequest req) {
        return new LinkResponse(true, auth.requestLink(req.email()));
    }

    @PostMapping("/verify")
    public MeDto verify(@RequestBody VerifyRequest req, HttpServletResponse response) {
        long personId = auth.consumeLink(req.token()).orElseThrow(() -> new ApiException(ErrorCode.LINK_INVALID));
        sessions.start(personId, response);
        return me(personId);
    }

    @PostMapping("/logout")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void logout(HttpServletRequest request, HttpServletResponse response) {
        sessions.end(request, response);
    }

    @GetMapping("/me")
    public MeDto me() {
        return me(access.currentPerson());
    }

    /** Staff look at their course as one of its students: read-only, until {@code DELETE} or sign-out. */
    @PostMapping("/view-as")
    public MeDto viewAs(@RequestBody ViewAsRequest req, HttpServletRequest request) {
        access.requireStaff(req.courseId());
        if (access.currentPerson().viewAs() != null) throw new ApiException(ErrorCode.VIEW_ONLY);
        return me(sessions.startViewAs(request, access.currentPerson(), req.courseId(), req.personId())
                .orElseThrow(() -> new ApiException(ErrorCode.VIEW_AS_NOT_ALLOWED)));
    }

    @DeleteMapping("/view-as")
    public MeDto endViewAs(HttpServletRequest request) {
        return me(sessions.endViewAs(request).orElseThrow(() -> new ApiException(ErrorCode.UNAUTHORIZED)));
    }

    private MeDto me(SisPrincipal p) {
        MeDto me = me(p.personId());
        if (p.viewAs() == null) return me;
        return new MeDto(me.id(), me.fullName(), me.email(), me.studentNo(), me.nickname(), me.username(),
                me.systemAdmin(), me.staff(), me.courses().stream().filter(c -> p.maySeeCourse(c.id())).toList(),
                new ViewAsDto(p.viewAs().courseId(), p.viewAs().actorName()));
    }

    private MeDto me(long personId) {
        Person p = personRepo.findById(personId).orElseThrow(() -> new ApiException(ErrorCode.UNAUTHORIZED));
        List<MyCourseDto> courses = enrollmentRepo.findLiveByPerson(personId).stream().map(MyCourseDto::from).toList();
        boolean staff = p.isSystemAdmin() || courses.stream().anyMatch(c -> !"STUDENT".equals(c.role()));
        return new MeDto(p.getId(), p.getFullName(), p.getEmail(), p.getStudentNo(), p.getNickname(),
                p.getUsername(), p.isSystemAdmin(), staff, courses, null);
    }
}
