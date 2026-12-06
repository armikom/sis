package com.armikom.sis.attendance;

import com.armikom.sis.checkin.AttemptState;
import com.armikom.sis.common.ApiException;
import com.armikom.sis.common.ErrorCode;
import com.armikom.sis.security.DeviceHint;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.time.Duration;
import java.util.List;
import java.util.Locale;
import java.util.Map;

@RestController
@RequestMapping("/api/sessions/{sessionId}")
public class AttendanceController {

    private final AttendanceService service;
    private final DeviceHint deviceHint;

    public AttendanceController(AttendanceService service, DeviceHint deviceHint) {
        this.service = service;
        this.deviceHint = deviceHint;
    }

    public record DecideRequest(String decision, String note) {}
    /** {@code excused}: record as away with leave (izinli) instead of present. */
    public record ManualRequest(String studentNo, String note, Boolean excused) {}
    public record BulkRequest(List<String> studentNumbers, String note, Boolean excused) {}
    public record BulkResultDto(int added, int skipped, List<String> errors, List<String> notInRoster) {}
    public record AttemptDto(String studentNo, String resultCode, String deviceHint,
                             String conflictStudentNo, String createdAt) {}

    @GetMapping("/attendances")
    public List<AttendanceDto> list(@PathVariable long sessionId) {
        return service.list(sessionId).stream().map(this::dto).toList();
    }

    @PatchMapping("/attendances/{attId}")
    public AttendanceDto decide(@PathVariable long sessionId, @PathVariable long attId,
                                @RequestBody DecideRequest req) {
        return dto(service.decide(sessionId, attId,
                parse(TeacherDecision.class, req.decision(), "decision"), req.note()));
    }

    @PostMapping("/attendances/manual")
    @ResponseStatus(HttpStatus.CREATED)
    public AttendanceDto manual(@PathVariable long sessionId, @RequestBody ManualRequest req) {
        return dto(service.manualAdd(sessionId, req.studentNo(), req.note(), Boolean.TRUE.equals(req.excused())));
    }

    @PostMapping("/attendances/bulk")
    public BulkResultDto bulkAdd(@PathVariable long sessionId, @RequestBody BulkRequest req) {
        if (req.studentNumbers() == null || req.studentNumbers().isEmpty()) {
            throw new ApiException(ErrorCode.VALIDATION_ERROR, Map.of("studentNumbers", "Liste boş olamaz"));
        }
        var result = service.bulkAdd(sessionId, req.studentNumbers(), req.note(),
                Boolean.TRUE.equals(req.excused()));
        return new BulkResultDto(result.added(), result.skipped(), result.errors(), result.notInRoster());
    }

    @DeleteMapping("/attendances/{attId}")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void delete(@PathVariable long sessionId, @PathVariable long attId) {
        service.delete(sessionId, attId);
    }

    @GetMapping("/attendances/{attId}/frame")
    public ResponseEntity<byte[]> frame(@PathVariable long sessionId, @PathVariable long attId) {
        byte[] data = service.loadFrame(sessionId, attId);
        return ResponseEntity.ok()
                .cacheControl(CacheControl.maxAge(Duration.ofHours(1)).cachePrivate())
                .contentType(MediaType.IMAGE_JPEG)
                .body(data);
    }

    @GetMapping("/attendances/{attId}/selfie")
    public ResponseEntity<byte[]> selfie(@PathVariable long sessionId, @PathVariable long attId) {
        byte[] data = service.loadSelfie(sessionId, attId);
        return ResponseEntity.ok()
                .cacheControl(CacheControl.maxAge(Duration.ofHours(1)).cachePrivate())
                .contentType(MediaType.IMAGE_JPEG)
                .body(data);
    }

    @GetMapping("/attempts")
    public List<AttemptDto> attempts(@PathVariable long sessionId,
                                     @RequestParam(defaultValue = "REJECTED") String state) {
        return service.attempts(sessionId, parse(AttemptState.class, state, "state")).stream()
                .map(v -> new AttemptDto(v.attempt().getStudentNo(), v.attempt().getResultCode(),
                        deviceHint.of(v.attempt().getDeviceId()), v.conflictStudentNo(),
                        v.attempt().getCreatedAt().toString()))
                .toList();
    }

    @PostMapping("/reevaluate")
    public Map<String, Integer> reevaluate(@PathVariable long sessionId) {
        return Map.of("updated", service.reevaluate(sessionId));
    }

    private AttendanceDto dto(Attendance a) {
        return AttendanceDto.from(a, deviceHint.of(a.getDeviceId()));
    }

    private static <E extends Enum<E>> E parse(Class<E> type, String value, String field) {
        try {
            return Enum.valueOf(type, value.trim().toUpperCase(Locale.ROOT));
        } catch (RuntimeException e) {
            throw new ApiException(ErrorCode.VALIDATION_ERROR, Map.of(field, "Geçersiz değer"));
        }
    }
}
