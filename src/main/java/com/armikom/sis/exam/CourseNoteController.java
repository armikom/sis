package com.armikom.sis.exam;

import com.armikom.sis.exam.CourseNoteService.CourseNoteDto;
import com.armikom.sis.exam.CourseNoteService.CourseNoteRequest;
import com.armikom.sis.exam.TransferService.PairsRequest;
import com.armikom.sis.exam.TransferService.TransferDto;
import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.*;

import java.util.List;

/** Course notes (staff "course memory") and the transfer analysis of an exam. Staff only. */
@RestController
@RequestMapping("/api")
public class CourseNoteController {

    private final CourseNoteService notes;
    private final TransferService transfer;

    public CourseNoteController(CourseNoteService notes, TransferService transfer) {
        this.notes = notes;
        this.transfer = transfer;
    }

    @GetMapping("/courses/{courseId}/notes")
    public List<CourseNoteDto> list(@PathVariable long courseId,
                                    @RequestParam(required = false) String studentNo,
                                    @RequestParam(required = false) String topic,
                                    @RequestParam(required = false) Long examId) {
        return notes.list(courseId, studentNo, topic, examId);
    }

    @PostMapping("/courses/{courseId}/notes")
    @ResponseStatus(HttpStatus.CREATED)
    public CourseNoteDto create(@PathVariable long courseId, @RequestBody CourseNoteRequest req) {
        return notes.create(courseId, req);
    }

    @PutMapping("/notes/{id}")
    public CourseNoteDto update(@PathVariable long id, @RequestBody CourseNoteRequest req) {
        return notes.update(id, req);
    }

    @DeleteMapping("/notes/{id}")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void delete(@PathVariable long id) {
        notes.delete(id);
    }

    @GetMapping("/exams/{id}/transfer")
    public TransferDto transfer(@PathVariable long id) {
        return transfer.transfer(id);
    }

    @PutMapping("/exams/{id}/pairs")
    public TransferDto setPairs(@PathVariable long id, @RequestBody PairsRequest req) {
        return transfer.setPairs(id, req);
    }
}
