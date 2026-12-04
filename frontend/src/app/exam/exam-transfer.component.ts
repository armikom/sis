import { Component, computed, inject, input, OnInit, signal } from '@angular/core';
import { RouterLink } from '@angular/router';
import { ApiService } from '../core/api.service';
import { errorMessage } from '../shared/errors';
import { optionLabels } from '../shared/question-labels';
import type { CourseNoteDto, CourseNoteRequest, ExamDto, RosterEntryDto, TransferDto, TransferQuestionDto } from '../core/api.models';
import { CourseNoteFormComponent } from './course-note-form.component';
import { formatPercent, rateLevel } from './exam-detail.logic';
import {
  BAND_LABELS, BAND_TEXTS, candidateGroups, formatPoints, formatShare, PairRow, pairRows, pairsDirty, pairsRequest,
  transferChoices, transferSummary,
} from './transfer.logic';

/**
 * Transfer analysis of an exam: pairs its questions with isomorphic questions of other exams of the course and
 * compares the same students' success (did the earlier score come from learning or from recognising questions?).
 */
@Component({
  selector: 'app-exam-transfer',
  imports: [RouterLink, CourseNoteFormComponent],
  template: `
    @if (error()) { <p class="form-error" role="alert">{{ error() }}</p> }
    @if (data(); as t) {
      <p class="text-sm text-secondary intro">
        Bu sınavın sorularını, dersin başka bir sınavındaki <strong>eş yapılı</strong> (aynı kavramı farklı yüzeyle soran) sorularla eşleyin.
        Aynı öğrencilerin iki sorudaki başarısı karşılaştırılır; isteğe bağlı <strong>tanıma çeldiricisi</strong>, önceki sorunun cevabını tekrar eden yanlış şıktır.
      </p>

      @if (t.candidates.length === 0) {
        <p class="hint text-sm">Eşleştirme için dersin başka bir sınavı gerekiyor.</p>
      } @else {
        <div class="flex-gap editor-bar">
          <button type="button" class="btn btn-outline btn-sm" (click)="editorOpen.set(!editorOpen())" [attr.aria-expanded]="editorOpen()">
            {{ editorOpen() ? 'Eşleştirmeyi gizle' : (t.pairedQuestions > 0 ? 'Eşleştirmeyi düzenle (' + t.pairedQuestions + ' soru)' : 'Soruları eşleştir') }}
          </button>
          @if (t.pairedQuestions > 0 && !noteOpen()) {
            <button type="button" class="btn btn-outline btn-sm" (click)="openNote(t)">Ders hafızasına not ekle</button>
          }
          @if (noteSaved()) { <span class="text-success text-sm" role="status">Not kaydedildi · <a [routerLink]="['/t/courses', exam().courseId, 'learning']" fragment="course-notes">Ders hafızası</a></span> }
        </div>

        @if (noteOpen()) {
          <div class="card panel">
            <h3 class="panel-title">Ders hafızasına not</h3>
            <app-course-note-form [courseId]="exam().courseId" [initial]="noteInitial()" [topics]="examTopics()" [students]="rosterStudents()"
              [exams]="noteExams()" (saved)="onNoteSaved($event)" (cancelled)="noteOpen.set(false)" />
          </div>
        }

        @if (editorOpen()) {
          <div class="card panel">
            <h3 class="panel-title">Soru eşleştirme</h3>
            <div class="table-wrap">
              <table>
                <thead><tr><th>Soru</th><th>Konu</th><th>Eş soru (önceki sınav)</th><th>Tanıma çeldiricisi</th></tr></thead>
                <tbody>
                  @for (r of rows(); track r.questionId; let i = $index) {
                    <tr>
                      <td>{{ r.label }}</td>
                      <td>{{ r.topic ?? '—' }}</td>
                      <td>
                        <select class="form-input pair-select" [attr.aria-label]="r.label + '. sorunun eşi'" (change)="setPair(i, $any($event.target).value)">
                          <option value="" [selected]="r.pairedQuestionId == null">— Eş yok —</option>
                          @for (g of groups(); track g.examId) {
                            <optgroup [label]="g.title">
                              @for (o of g.options; track o.id) { <option [value]="o.id" [selected]="r.pairedQuestionId === o.id">{{ o.text }}</option> }
                            </optgroup>
                          }
                        </select>
                      </td>
                      <td>
                        @if (r.wrongChoices.length > 0) {
                          <select class="form-input rc-select" [attr.aria-label]="r.label + '. sorunun tanıma çeldiricisi'" [disabled]="r.pairedQuestionId == null"
                            (change)="setRecognition(i, $any($event.target).value)">
                            <option value="" [selected]="!r.recognitionChoice">— Yok —</option>
                            @for (l of r.wrongChoices; track l) { <option [value]="l" [selected]="r.recognitionChoice === l">{{ l }}</option> }
                          </select>
                        } @else { <span class="text-secondary">—</span> }
                      </td>
                    </tr>
                  }
                </tbody>
              </table>
            </div>
            @if (saveError()) { <p class="form-error" role="alert">{{ saveError() }}</p> }
            <div class="flex-gap">
              <button type="button" class="btn btn-primary btn-sm" (click)="savePairs()" [disabled]="saving() || !dirty()">{{ saving() ? 'Kaydediliyor…' : 'Eşleştirmeyi kaydet' }}</button>
              @if (dirty()) { <button type="button" class="btn btn-outline btn-sm" (click)="resetRows(t)" [disabled]="saving()">Değişiklikleri geri al</button> }
              @if (savedMsg()) { <span class="text-success text-sm" role="status">{{ savedMsg() }}</span> }
            </div>
          </div>
        }
      }

      @if (t.pairedQuestions > 0) {
        @if (t.participants === 0 || t.band == null) {
          <p class="hint text-sm">Eşleşmiş {{ t.pairedQuestions }} soru var; sonuçlar girildiğinde transfer analizi burada görünür.</p>
        } @else {
          <div class="tiles">
            <div class="card tile">
              <div class="text-sm text-secondary">Bu sınav ortalaması</div>
              <div class="tile-value">{{ pct(t.average) }}</div>
              <div class="text-sm text-secondary">{{ t.participants }} öğrenci</div>
            </div>
            <div class="card tile">
              <div class="text-sm text-secondary">Aynı öğrenciler, önceki sınav</div>
              <div class="tile-value">{{ pct(t.earlierAverage) }}</div>
              <div class="text-sm text-secondary">eşlerin geldiği sınav(lar)</div>
            </div>
            <div class="card tile">
              <div class="text-sm text-secondary">Tanıma çeldiricisi oranı</div>
              <div class="tile-value">{{ share(t.recognitionShare) }}</div>
              <div class="text-sm text-secondary">
                @if (t.recognitionOpportunities) { {{ t.recognitionPicks ?? 0 }} / {{ t.recognitionOpportunities }} seçim · } {{ t.studentsWithRecognition }} öğrenci
              </div>
            </div>
          </div>
          <div class="card band" [attr.data-band]="t.band">
            <strong>{{ bandLabels[t.band] }}</strong> <span class="text-sm text-secondary">({{ t.band }})</span>
            <p>{{ bandTexts[t.band] }}</p>
            <p class="text-sm text-secondary">Bant: ortalama ≥ %85 transfer, %70–85 kısmi, &lt; %70 tanıma. Düşüş eşiği {{ points(t.thresholds['drop'] ?? 0.15) }} puan, çeldirici eşiği {{ pct(t.thresholds['recognition'] ?? 0.1) }}.</p>
          </div>

          <h3>Sorular</h3>
          <div class="table-wrap">
            <table>
              <thead><tr>
                <th>Soru</th><th>Konu</th><th>Eş soru</th><th class="num" title="Eş soru, iki soruyu da cevaplayan öğrenciler">Eş %</th>
                <th class="num" title="Bu soru, aynı öğrenciler">Bu %</th><th class="num" title="Yüzde puan">Düşüş</th>
                <th>Tanıma çeldiricisi</th><th>Seçenek dağılımı</th>
              </tr></thead>
              <tbody>
                @for (q of t.questions; track q.questionId) {
                  <tr [class.muted-row]="q.pairedQuestionId == null">
                    <td>{{ q.label }}</td>
                    <td>{{ q.topic ?? '—' }}</td>
                    <td>@if (q.pairedQuestionId != null) { {{ q.pairedExamTitle }} · {{ q.pairedLabel }} } @else { <span class="text-secondary">—</span> }</td>
                    <td class="num">{{ pct(q.pairedRate) }}</td>
                    <td class="num"><span class="rate-text" [attr.data-level]="level(q.rateSameStudents)">{{ pct(q.rateSameStudents) }}</span>
                      @if (q.pairedQuestionId != null) { <div class="text-sm text-secondary">{{ q.sameStudents }} öğr.</div> }</td>
                    <td class="num"><span [class.flag]="q.dropFlag">{{ points(q.drop) }}</span></td>
                    <td>
                      @if (q.recognitionChoice) {
                        <span [class.flag]="q.recognitionFlag">{{ q.recognitionChoice }}: {{ share(q.recognitionShare) }}</span>
                        <span class="text-sm text-secondary"> ({{ q.recognitionCount ?? 0 }})</span>
                      } @else { <span class="text-secondary">—</span> }
                    </td>
                    <td class="choices">
                      @for (c of choicesFor(q); track c.key) {
                        <span class="choice" [class.correct]="c.correct" [class.flag]="q.recognitionFlag && c.key === q.recognitionChoice">{{ c.label }} {{ c.count }}</span>
                      } @empty { <span class="text-secondary">—</span> }
                    </td>
                  </tr>
                }
              </tbody>
            </table>
          </div>

          <h3>Öğrenciler</h3>
          <p class="text-sm text-secondary">İşaretli: önceki sınavda ≥ {{ pct(t.thresholds['studentHigh'] ?? 0.9) }} alıp bu sınavda &lt; {{ pct(t.thresholds['studentLow'] ?? 0.55) }} kalan ya da en az {{ t.thresholds['studentRecognition'] ?? 2 }} tanıma çeldiricisi seçen öğrenciler (üstte).</p>
          <div class="table-wrap">
            <table>
              <thead><tr><th>No</th><th>Ad Soyad</th><th class="num">Bu sınav</th><th class="num">Önceki</th><th class="num" title="Eşleşmiş sorularda, yüzde puan">Düşüş</th><th>Tanıma seçimleri</th></tr></thead>
              <tbody>
                @for (s of t.students; track s.studentNo) {
                  <tr [class.flag-row]="s.flagged">
                    <td class="text-mono">{{ s.studentNo }}</td>
                    <td>{{ s.fullName }}@if (s.flagged) { <span class="badge badge-danger flag-badge">İşaretli</span> }</td>
                    <td class="num"><span class="rate-text" [attr.data-level]="level(s.percent)">{{ pct(s.percent) }}</span></td>
                    <td class="num">{{ pct(s.earlierPercent) }}</td>
                    <td class="num">{{ points(s.drop) }}</td>
                    <td>{{ s.recognitionChoices.length ? s.recognitionChoices.join(', ') : '—' }}</td>
                  </tr>
                } @empty {
                  <tr><td colspan="6" class="text-secondary">Öğrenci yok.</td></tr>
                }
              </tbody>
            </table>
          </div>
        }
      } @else if (t.candidates.length > 0 && !editorOpen()) {
        <p class="text-secondary text-sm">Henüz eşleşmiş soru yok.</p>
      }
    } @else if (!error()) {
      <p class="text-secondary">Yükleniyor…</p>
    }
  `,
  styles: [`
    .intro { max-width: 860px; }
    .hint { background: var(--c-warning-light); padding: var(--space-sm) var(--space-md); border-radius: var(--radius-md); }
    .editor-bar { flex-wrap: wrap; margin-bottom: var(--space-md); }
    .panel { padding: var(--space-md); margin-bottom: var(--space-md); }
    .panel-title { margin: 0 0 var(--space-sm); font-size: 1rem; }
    .pair-select { min-width: 220px; max-width: 420px; padding: 6px 8px; }
    .rc-select { width: auto; padding: 6px 8px; }
    .table-wrap { overflow-x: auto; border: 1px solid var(--c-border); border-radius: var(--radius-md); background: var(--c-surface); margin-bottom: var(--space-md); }
    .table-wrap table { min-width: 560px; }
    .num { text-align: right; white-space: nowrap; }
    .tiles { display: grid; grid-template-columns: repeat(auto-fit, minmax(160px, 1fr)); gap: var(--space-md); margin-bottom: var(--space-md); }
    .tile-value { font-size: 1.6rem; font-weight: 600; }
    .band { padding: var(--space-md); margin-bottom: var(--space-md); border-left: 4px solid var(--c-text-secondary); }
    .band p { margin: 4px 0 0; }
    .band[data-band='TRANSFER'] { border-left-color: var(--c-success); background: var(--c-success-light); }
    .band[data-band='PARTIAL'] { border-left-color: var(--c-warning); background: var(--c-warning-light); }
    .band[data-band='RECOGNITION'] { border-left-color: var(--c-danger); background: var(--c-danger-light); }
    h3 { margin: var(--space-md) 0 var(--space-sm); font-size: 1rem; }
    .rate-text { font-weight: 600; white-space: nowrap; }
    .rate-text[data-level='danger'] { color: var(--c-danger); }
    .rate-text[data-level='success'] { color: var(--c-success); }
    .flag { color: var(--c-danger); font-weight: 700; background: var(--c-danger-light); border-radius: 4px; padding: 0 4px; }
    .flag-row { background: var(--c-danger-light); }
    .flag-badge { margin-left: 4px; text-transform: none; }
    .muted-row td { color: var(--c-text-secondary); }
    .choices { white-space: nowrap; }
    .choice { display: inline-block; font-size: 0.8rem; margin-right: 6px; }
    .choice.correct { color: var(--c-success); font-weight: 700; }
  `],
})
export class ExamTransferComponent implements OnInit {
  private readonly api = inject(ApiService);

  readonly exam = input.required<ExamDto>();
  readonly roster = input<RosterEntryDto[]>([]);

  readonly data = signal<TransferDto | null>(null);
  readonly error = signal('');
  readonly rows = signal<PairRow[]>([]);
  readonly editorOpen = signal(false);
  readonly saving = signal(false);
  readonly saveError = signal('');
  readonly savedMsg = signal('');
  readonly noteOpen = signal(false);
  readonly noteInitial = signal<Partial<CourseNoteRequest> | null>(null);
  readonly noteSaved = signal(false);

  readonly groups = computed(() => candidateGroups(this.data()?.candidates ?? []));
  readonly dirty = computed(() => { const t = this.data(); return !!t && pairsDirty(this.rows(), t); });
  readonly examTopics = computed(() => [...new Set(this.exam().questions.map(q => q.topic?.trim()).filter((t): t is string => !!t))]);
  readonly rosterStudents = computed(() => this.roster().map(r => ({ studentNo: r.studentNo, fullName: r.fullName })));
  readonly noteExams = computed(() => {
    const e = this.exam();
    const others = (this.data()?.candidates ?? []).map(c => ({ id: c.examId, title: c.title }));
    return [{ id: e.id, title: e.title }, ...others];
  });
  private readonly labelsByQuestion = computed(() => new Map(this.exam().questions.map(q => [q.id, optionLabels(q)])));

  readonly bandLabels = BAND_LABELS;
  readonly bandTexts = BAND_TEXTS;
  readonly pct = formatPercent;
  readonly share = formatShare;
  readonly points = formatPoints;
  readonly level = rateLevel;

  async ngOnInit() {
    try {
      const t = await this.api.getExamTransfer(this.exam().id);
      this.apply(t);
      this.editorOpen.set(t.pairedQuestions === 0 && t.candidates.length > 0);
    } catch (e) { this.error.set(errorMessage(e)); }
  }

  private apply(t: TransferDto) {
    this.data.set(t);
    this.resetRows(t);
  }

  resetRows(t: TransferDto) { this.rows.set(pairRows(t, this.exam().questions)); }

  choicesFor(q: TransferQuestionDto) { return transferChoices(q, this.labelsByQuestion().get(q.questionId) ?? []); }

  setPair(i: number, value: string) {
    const id = value ? Number(value) : null;
    this.rows.update(rows => rows.map((r, j) => (j === i ? { ...r, pairedQuestionId: id, recognitionChoice: id == null ? null : r.recognitionChoice } : r)));
    this.savedMsg.set('');
  }

  setRecognition(i: number, value: string) {
    this.rows.update(rows => rows.map((r, j) => (j === i ? { ...r, recognitionChoice: value || null } : r)));
    this.savedMsg.set('');
  }

  async savePairs() {
    this.saving.set(true);
    this.saveError.set('');
    this.savedMsg.set('');
    try {
      const t = await this.api.saveExamPairs(this.exam().id, pairsRequest(this.rows()));
      this.apply(t);
      this.savedMsg.set(`Kaydedildi: ${t.pairedQuestions} soru eşleşti.`);
    } catch (e) { this.saveError.set(errorMessage(e)); }
    finally { this.saving.set(false); }
  }

  openNote(t: TransferDto) {
    this.noteInitial.set({ body: transferSummary(t), examId: t.examId });
    this.noteSaved.set(false);
    this.noteOpen.set(true);
  }

  onNoteSaved(_: CourseNoteDto) {
    this.noteOpen.set(false);
    this.noteSaved.set(true);
  }
}
