import { Component, computed, inject, input, OnInit, output, signal } from '@angular/core';
import { ApiService } from '../core/api.service';
import { errorMessage } from '../shared/errors';
import type { CourseNoteDto, CourseNoteRequest } from '../core/api.models';
import {
  examsWith, NOTE_MAX_BODY, NoteExamOption, noteError, NoteForm, noteFormFrom, noteRequest, NoteStudentOption,
  studentsWith, topicOptions,
} from './course-notes.logic';

/** Add or edit one course note ("ders hafızası"); creates/updates through the API and emits the saved note. */
@Component({
  selector: 'app-course-note-form',
  template: `
    <form class="note-form" (submit)="$event.preventDefault(); save()">
      <label class="field">Not
        <textarea class="form-input" rows="4" [attr.maxlength]="maxBody" required [value]="form().body"
          (input)="set('body', $any($event.target).value)"
          placeholder="Örn. Döngü sorularında sınır koşulları karıştırılıyor; bir sonraki derste iki örnek daha çözülecek."></textarea>
      </label>
      <div class="ties">
        <label class="field">Konu
          <select class="form-input" (change)="set('topic', $any($event.target).value)" aria-label="Konu">
            <option value="" [selected]="!form().topic">— Konu yok —</option>
            @for (t of topicList(); track t) { <option [value]="t" [selected]="form().topic === t">{{ t }}</option> }
          </select>
        </label>
        <label class="field">Öğrenci
          <select class="form-input" (change)="set('studentNo', $any($event.target).value)" [disabled]="lockStudent()" aria-label="Öğrenci">
            <option value="" [selected]="!form().studentNo">— Tüm sınıf —</option>
            @for (s of studentList(); track s.studentNo) {
              <option [value]="s.studentNo" [selected]="form().studentNo === s.studentNo">{{ s.fullName || '—' }} ({{ s.studentNo }})</option>
            }
          </select>
        </label>
        <label class="field">Sınav
          <select class="form-input" (change)="set('examId', $any($event.target).value)" aria-label="Sınav">
            <option value="" [selected]="!form().examId">— Sınav yok —</option>
            @for (e of examList(); track e.id) { <option [value]="e.id" [selected]="form().examId === '' + e.id">{{ e.title }}</option> }
          </select>
        </label>
      </div>
      @if (error()) { <p class="form-error" role="alert">{{ error() }}</p> }
      <div class="flex-gap">
        <button type="submit" class="btn btn-primary btn-sm" [disabled]="saving()">{{ saving() ? 'Kaydediliyor…' : (note() ? 'Kaydet' : 'Not ekle') }}</button>
        <button type="button" class="btn btn-outline btn-sm" (click)="cancelled.emit()" [disabled]="saving()">Vazgeç</button>
        <span class="text-sm text-secondary">{{ form().body.trim().length }} / {{ maxBody }}</span>
      </div>
    </form>
  `,
  styles: [`
    .note-form { display: flex; flex-direction: column; gap: 8px; }
    .field { display: flex; flex-direction: column; gap: 4px; font-size: 0.875rem; min-width: 0; }
    .ties { display: grid; grid-template-columns: repeat(auto-fit, minmax(180px, 1fr)); gap: 8px; }
    textarea { resize: vertical; }
  `],
})
export class CourseNoteFormComponent implements OnInit {
  private readonly api = inject(ApiService);

  readonly courseId = input.required<number | string>();
  /** The note to edit; null = new note. */
  readonly note = input<CourseNoteDto | null>(null);
  /** Prefill of a new note (student, exam, a generated summary …). */
  readonly initial = input<Partial<CourseNoteRequest> | null>(null);
  readonly topics = input<string[]>([]);
  readonly students = input<NoteStudentOption[]>([]);
  readonly exams = input<NoteExamOption[]>([]);
  /** The student is fixed (per-student view). */
  readonly lockStudent = input(false);

  readonly saved = output<CourseNoteDto>();
  readonly cancelled = output<void>();

  readonly form = signal<NoteForm>({ body: '', topic: '', studentNo: '', examId: '' });
  readonly saving = signal(false);
  readonly error = signal('');
  readonly maxBody = NOTE_MAX_BODY;

  readonly topicList = computed(() => {
    const cur = this.form().topic;
    return topicOptions(cur ? [...this.topics(), cur] : this.topics());
  });
  readonly studentList = computed(() => {
    const n = this.note();
    const cur = n?.studentNo ? { studentNo: n.studentNo, fullName: n.fullName ?? '' }
      : this.initial()?.studentNo ? { studentNo: this.initial()!.studentNo!, fullName: '' } : null;
    return studentsWith(this.students(), cur);
  });
  readonly examList = computed(() => {
    const n = this.note();
    return examsWith(this.exams(), n?.examId != null ? { id: n.examId, title: n.examTitle ?? 'Sınav #' + n.examId } : null);
  });

  ngOnInit() { this.form.set(noteFormFrom(this.note(), this.initial())); }

  set(key: keyof NoteForm, value: string) {
    this.form.update(f => ({ ...f, [key]: value }));
    if (this.error()) this.error.set('');
  }

  async save() {
    const invalid = noteError(this.form());
    if (invalid) { this.error.set(invalid); return; }
    this.saving.set(true);
    this.error.set('');
    try {
      const req = noteRequest(this.form());
      const n = this.note();
      this.saved.emit(n ? await this.api.updateCourseNote(n.id, req) : await this.api.createCourseNote(this.courseId(), req));
    } catch (e) { this.error.set(errorMessage(e)); }
    finally { this.saving.set(false); }
  }
}
