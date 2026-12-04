import { Component, computed, effect, inject, input, output, signal, untracked } from '@angular/core';
import { RouterLink } from '@angular/router';
import { ApiService } from '../core/api.service';
import { errorMessage } from '../shared/errors';
import type { CourseNoteDto } from '../core/api.models';
import { CourseNoteFormComponent } from './course-note-form.component';
import {
  filterNotes, formatNoteTime, NoteExamOption, noteStudents, NoteStudentOption, topicOptions, wasEdited,
} from './course-notes.logic';

/**
 * Course memory ("ders hafızası"): staff notes of a course, newest first, with add / edit / delete.
 * With `studentNo` it shows only that student's notes and new notes are tied to the student.
 */
@Component({
  selector: 'app-course-notes',
  imports: [RouterLink, CourseNoteFormComponent],
  template: `
    <div class="notes">
      <div class="flex-gap toolbar-row">
        @if (!adding()) {
          <button type="button" class="btn btn-primary btn-sm" (click)="startAdd()">+ Not ekle</button>
        }
        @if (!studentNo() && notes().length > 0) {
          <select class="form-input filter" aria-label="Konuya göre süz" (change)="topicFilter.set($any($event.target).value)">
            <option value="" [selected]="!topicFilter()">Tüm konular</option>
            @for (t of filterTopics(); track t) { <option [value]="t" [selected]="topicFilter() === t">{{ t }}</option> }
          </select>
          <select class="form-input filter" aria-label="Öğrenciye göre süz" (change)="studentFilter.set($any($event.target).value)">
            <option value="" [selected]="!studentFilter()">Tüm öğrenciler</option>
            @for (s of filterStudents(); track s.studentNo) { <option [value]="s.studentNo" [selected]="studentFilter() === s.studentNo">{{ s.fullName || s.studentNo }}</option> }
          </select>
        }
      </div>

      @if (adding()) {
        <div class="card form-card">
          <app-course-note-form [courseId]="courseId()" [topics]="topics()" [students]="students()" [exams]="exams()"
            [initial]="studentNo() ? { studentNo: studentNo()! } : null" [lockStudent]="!!studentNo()"
            (saved)="onSaved($event)" (cancelled)="adding.set(false)" />
        </div>
      }
      @if (error()) { <p class="form-error" role="alert">{{ error() }}</p> }

      @if (loading() && notes().length === 0) {
        <p class="text-secondary text-sm">Yükleniyor…</p>
      } @else if (notes().length === 0) {
        <p class="text-secondary text-sm">{{ studentNo() ? 'Bu öğrenci için not yok.' : 'Henüz not yok. Derste gözlemlerinizi, sınav yorumlarınızı ve öğrenci notlarınızı buraya yazın; ders ekibindeki herkes görür.' }}</p>
      } @else {
        <ul class="note-list">
          @for (n of visible(); track n.id) {
            <li class="card note">
              @if (editing() === n.id) {
                <app-course-note-form [courseId]="courseId()" [note]="n" [topics]="topics()" [students]="students()" [exams]="exams()"
                  [lockStudent]="!!studentNo()" (saved)="onSaved($event)" (cancelled)="editing.set(null)" />
              } @else {
                <div class="note-head">
                  @if (n.topic) { <span class="badge badge-info tie">{{ n.topic }}</span> }
                  @if (n.studentNo && !studentNo()) {
                    <a class="badge badge-warning tie" [routerLink]="[]" [queryParams]="{ student: n.studentNo }" queryParamsHandling="merge">{{ n.fullName || n.studentNo }}</a>
                  }
                  @if (n.examId) { <a class="badge badge-success tie" [routerLink]="['/t/exams', n.examId]">{{ n.examTitle || 'Sınav' }}</a> }
                  <span class="text-sm text-secondary meta">{{ n.authorName || '—' }} · {{ when(n.createdAt) }}@if (edited(n)) { · düzenlendi }</span>
                  <span class="actions">
                    <button type="button" class="btn btn-outline btn-sm" (click)="startEdit(n.id)">Düzenle</button>
                    <button type="button" class="btn-icon text-danger" (click)="remove(n)" aria-label="Notu sil" title="Notu sil">✕</button>
                  </span>
                </div>
                <div class="body">{{ n.body }}</div>
              }
            </li>
          } @empty {
            <li class="text-secondary text-sm">Süzgece uyan not yok.</li>
          }
        </ul>
      }
    </div>
  `,
  styles: [`
    .notes { display: flex; flex-direction: column; gap: var(--space-sm); margin-bottom: var(--space-md); }
    .toolbar-row { flex-wrap: wrap; }
    .filter { width: auto; max-width: 240px; padding: 6px 10px; }
    .form-card { padding: var(--space-md); }
    .note-list { list-style: none; margin: 0; padding: 0; display: flex; flex-direction: column; gap: var(--space-sm); }
    .note { padding: 10px var(--space-md); }
    .note-head { display: flex; flex-wrap: wrap; align-items: center; gap: 6px; }
    .tie { text-transform: none; }
    a.tie:hover { text-decoration: none; filter: brightness(0.95); }
    .meta { flex: 1 1 auto; }
    .actions { display: inline-flex; align-items: center; gap: 4px; margin-left: auto; }
    .body { white-space: pre-wrap; overflow-wrap: anywhere; margin-top: 6px; }
  `],
})
export class CourseNotesComponent {
  private readonly api = inject(ApiService);

  readonly courseId = input.required<number | string>();
  /** Only this student's notes; new notes are tied to the student. */
  readonly studentNo = input<string | null | undefined>(null);
  readonly topics = input<string[]>([]);
  readonly students = input<NoteStudentOption[]>([]);
  readonly exams = input<NoteExamOption[]>([]);
  /** Bump to reload (another list on the page changed a note). */
  readonly reloadKey = input(0);

  /** A note was added, edited or deleted. */
  readonly changed = output<void>();

  readonly notes = signal<CourseNoteDto[]>([]);
  readonly loading = signal(false);
  readonly error = signal('');
  readonly adding = signal(false);
  readonly editing = signal<number | null>(null);
  readonly topicFilter = signal('');
  readonly studentFilter = signal('');

  readonly visible = computed(() => (this.studentNo() ? this.notes() : filterNotes(this.notes(), this.topicFilter(), this.studentFilter())));
  readonly filterTopics = computed(() => topicOptions([], this.notes()));
  readonly filterStudents = computed(() => noteStudents(this.notes()));

  readonly when = formatNoteTime;
  readonly edited = wasEdited;

  private seq = 0;

  constructor() {
    effect(() => {
      const courseId = this.courseId();
      const studentNo = this.studentNo() || undefined;
      this.reloadKey();
      untracked(() => {
        this.adding.set(false);
        this.editing.set(null);
        void this.load(courseId, studentNo);
      });
    });
  }

  private async load(courseId: number | string, studentNo?: string) {
    const seq = ++this.seq;
    this.loading.set(true);
    this.error.set('');
    try {
      const list = await this.api.getCourseNotes(courseId, studentNo ? { studentNo } : {});
      if (seq === this.seq) this.notes.set(list);
    } catch (e) {
      if (seq === this.seq) this.error.set(errorMessage(e));
    } finally {
      if (seq === this.seq) this.loading.set(false);
    }
  }

  startAdd() { this.editing.set(null); this.adding.set(true); }
  startEdit(id: number) { this.adding.set(false); this.editing.set(id); }

  onSaved(n: CourseNoteDto) {
    const belongs = !this.studentNo() || n.studentNo === this.studentNo();
    this.notes.update(list => {
      const rest = list.filter(x => x.id !== n.id);
      if (!belongs) return rest;
      return list.some(x => x.id === n.id) ? list.map(x => (x.id === n.id ? n : x)) : [n, ...rest];
    });
    this.adding.set(false);
    this.editing.set(null);
    this.changed.emit();
  }

  async remove(n: CourseNoteDto) {
    const preview = n.body.length > 60 ? n.body.slice(0, 59) + '…' : n.body;
    if (!confirm(`Bu not silinsin mi?\n\n"${preview}"`)) return;
    this.error.set('');
    try {
      await this.api.deleteCourseNote(n.id);
      this.notes.update(list => list.filter(x => x.id !== n.id));
      this.changed.emit();
    } catch (e) { this.error.set(errorMessage(e)); }
  }
}
