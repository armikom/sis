import { TestBed } from '@angular/core/testing';
import { App } from './app';
import { provideRouter } from '@angular/router';
import { provideHttpClient } from '@angular/common/http';
import { AuthService } from './core/auth.service';

describe('App', () => {
  beforeEach(async () => {
    await TestBed.configureTestingModule({
      imports: [App],
      providers: [provideRouter([]), provideHttpClient()],
    }).compileComponents();
  });

  it('should create the app', () => {
    const fixture = TestBed.createComponent(App);
    const app = fixture.componentInstance;
    expect(app).toBeTruthy();
  });

  it('shows the student view bar only while viewing as a student', async () => {
    const fixture = TestBed.createComponent(App);
    const me = { id: 7, fullName: 'Deneme Öğrenci', email: null, studentNo: '1001', nickname: 'x', username: null,
      systemAdmin: false, staff: false, courses: [] };
    const auth = TestBed.inject(AuthService);
    auth.user.set(me);
    await fixture.whenStable();
    expect(fixture.nativeElement.textContent).not.toContain('Öğrenci görünümü');
    auth.user.set({ ...me, viewAs: { courseId: 3, actorName: 'Hoca' } });
    await fixture.whenStable();
    expect(fixture.nativeElement.textContent).toContain('Deneme Öğrenci');
    expect(fixture.nativeElement.querySelector('button').textContent).toContain('Hesabıma dön');
  });
});
