import { Component, inject, signal } from '@angular/core';
import { AuthService } from '../core/auth.service';
import { errorMessage } from './errors';
import { MSG } from './messages';

/** Bar at the bottom of every page while a staff member looks at SIS as a student, with the way back. */
@Component({
  selector: 'app-view-as-banner',
  template: `
    @if (auth.user(); as u) {
      @if (u.viewAs) {
        <div class="bar no-print" role="status">
          <span><strong>{{ m.banner }}:</strong> {{ u.fullName }} @if (u.studentNo) { ({{ u.studentNo }}) } · {{ error() || m.readOnly }}</span>
          <button class="btn btn-sm" [disabled]="busy()" (click)="back()">{{ m.back }}</button>
        </div>
      }
    }
  `,
  styles: [`
    :host { display: block; position: sticky; bottom: 0; z-index: 50; }
    .bar { display: flex; flex-wrap: wrap; align-items: center; justify-content: center; gap: 8px 16px; padding: 8px 16px;
      background: #7c2d12; color: #fff; font-size: 0.9rem; }
    .btn { background: #fff; color: #7c2d12; }
  `],
})
export class ViewAsBannerComponent {
  readonly auth = inject(AuthService);
  readonly m = MSG.viewAs;
  readonly busy = signal(false);
  readonly error = signal('');

  async back() {
    this.busy.set(true);
    try {
      await this.auth.endViewAs();
    } catch (e) {
      this.error.set(errorMessage(e));
      this.busy.set(false);
    }
  }
}
