import { Injectable, inject } from '@angular/core';
import { HttpClient, HttpParams } from '@angular/common/http';
import { firstValueFrom } from 'rxjs';
import type * as M from './api.models';

@Injectable({ providedIn: 'root' })
export class ApiService {
  private readonly http = inject(HttpClient);

  /* Auth */
  csrf() { return firstValueFrom(this.http.get('/api/auth/csrf', { responseType: 'text', observe: 'response' })); }
  login(username: string, password: string) { return firstValueFrom(this.http.post<M.MeDto>('/api/auth/login', { username, password })); }
  requestLink(email: string) { return firstValueFrom(this.http.post<M.LinkRequestResult>('/api/auth/request', { email })); }
  verifyLink(token: string) { return firstValueFrom(this.http.post<M.MeDto>('/api/auth/verify', { token })); }
  logout() { return firstValueFrom(this.http.post<void>('/api/auth/logout', {})); }
  viewAs(courseId: number, personId: number) { return firstValueFrom(this.http.post<M.MeDto>('/api/auth/view-as', { courseId, personId })); }
  endViewAs() { return firstValueFrom(this.http.delete<M.MeDto>('/api/auth/view-as')); }
  me() { return firstValueFrom(this.http.get<M.MeDto>('/api/auth/me')); }

  /* People (system admin) */
  getPersons(q = '') { return firstValueFrom(this.http.get<M.PersonDto[]>('/api/admin/persons', { params: { q } })); }
  createPerson(p: M.PersonRequest) { return firstValueFrom(this.http.post<M.PersonDto>('/api/admin/persons', p)); }
  updatePerson(id: number, p: M.PersonRequest) { return firstValueFrom(this.http.patch<M.PersonDto>(`/api/admin/persons/${id}`, p)); }
  deletePerson(id: number) { return firstValueFrom(this.http.delete<void>(`/api/admin/persons/${id}`)); }

  /* Courses */
  getCourse(id: number | string) { return firstValueFrom(this.http.get<M.CourseDto>(`/api/courses/${id}`)); }
  getCourses() { return firstValueFrom(this.http.get<M.CourseDto[]>('/api/courses')); }
  createCourse(c: M.CourseRequest) { return firstValueFrom(this.http.post<M.CourseDto>('/api/courses', c)); }
  updateCourse(id: number, c: M.CourseRequest) { return firstValueFrom(this.http.put<M.CourseDto>(`/api/courses/${id}`, c)); }
  archiveCourse(id: number, archived: boolean) { return firstValueFrom(this.http.post<M.CourseDto>(`/api/courses/${id}/${archived ? 'archive' : 'unarchive'}`, {})); }
  deleteCourse(id: number) { return firstValueFrom(this.http.delete<void>(`/api/courses/${id}`)); }
  getRoster(courseId: number) { return firstValueFrom(this.http.get<M.RosterEntryDto[]>(`/api/courses/${courseId}/roster`)); }
  importRoster(courseId: number, file: File, mode: string) {
    const fd = new FormData(); fd.append('file', file);
    return firstValueFrom(this.http.post<M.RosterImportResult>(`/api/courses/${courseId}/roster/import`, fd, { params: { mode } }));
  }
  importRosterText(courseId: number, text: string, mode: string) { return firstValueFrom(this.http.post<M.RosterImportResult>(`/api/courses/${courseId}/roster/import`, { text, mode })); }
  addRosterEntry(courseId: number, e: { studentNo: string; fullName: string; email?: string }) { return firstValueFrom(this.http.post<M.RosterEntryDto>(`/api/courses/${courseId}/roster`, e)); }
  deleteRosterEntry(courseId: number, personId: number) { return firstValueFrom(this.http.delete<void>(`/api/courses/${courseId}/roster/${personId}`)); }
  getStaff(courseId: number) { return firstValueFrom(this.http.get<M.StaffMemberDto[]>(`/api/courses/${courseId}/staff`)); }
  addStaff(courseId: number, s: { email: string; fullName: string; role: string }) { return firstValueFrom(this.http.post<M.StaffMemberDto>(`/api/courses/${courseId}/staff`, s)); }
  removeStaff(courseId: number, personId: number) { return firstValueFrom(this.http.delete<void>(`/api/courses/${courseId}/staff/${personId}`)); }

  /* Student self-service */
  getCourseStudent(courseId: number | string, personId: number | string) { return firstValueFrom(this.http.get<M.StaffStudentDto>(`/api/courses/${courseId}/students/${personId}`)); }
  getMyResults(courseId: number | string) { return firstValueFrom(this.http.get<M.MyResultDto[]>(`/api/courses/${courseId}/my-results`)); }
  getMyResult(courseId: number | string, examId: number | string) { return firstValueFrom(this.http.get<M.MyResultDetailDto>(`/api/courses/${courseId}/my-results/${examId}`)); }

  /* Classrooms */
  getClassrooms() { return firstValueFrom(this.http.get<M.ClassroomDto[]>('/api/classrooms')); }
  createClassroom(c: { name: string; latitude?: number; longitude?: number; radiusM?: number; bleBeaconId?: string }) { return firstValueFrom(this.http.post<M.ClassroomDto>('/api/classrooms', c)); }
  updateClassroom(id: number, c: { name: string; latitude?: number; longitude?: number; radiusM?: number; bleBeaconId?: string }) { return firstValueFrom(this.http.put<M.ClassroomDto>(`/api/classrooms/${id}`, c)); }
  deleteClassroom(id: number) { return firstValueFrom(this.http.delete<void>(`/api/classrooms/${id}`)); }
  generateBleKey(id: number) { return firstValueFrom(this.http.post<M.BleKeyResult>(`/api/classrooms/${id}/ble-key`, {})); }

  /* Sessions */
  getSessions(courseId?: number | string, status?: string) {
    let p = new HttpParams();
    if (courseId) p = p.set('courseId', courseId);
    if (status) p = p.set('status', status);
    return firstValueFrom(this.http.get<M.SessionDto[]>('/api/sessions', { params: p }));
  }
  getSession(id: number) { return firstValueFrom(this.http.get<M.SessionDto>(`/api/sessions/${id}`)); }
  createSession(s: Record<string, unknown>) { return firstValueFrom(this.http.post<M.SessionDto>('/api/sessions', s)); }
  openSession(id: number) { return firstValueFrom(this.http.post<M.SessionDto>(`/api/sessions/${id}/open`, {})); }
  extendSession(id: number, minutes: number) { return firstValueFrom(this.http.post<M.SessionDto>(`/api/sessions/${id}/extend`, { minutes })); }
  closeSession(id: number) { return firstValueFrom(this.http.post<M.SessionDto>(`/api/sessions/${id}/close`, {})); }
  reopenSession(id: number, minutes = 15) { return firstValueFrom(this.http.post<M.SessionDto>(`/api/sessions/${id}/reopen`, { minutes })); }
  mergeSessions(sessionIds: number[]) { return firstValueFrom(this.http.post<M.SessionDto>('/api/sessions/merge', { sessionIds })); }
  unmergeSession(id: number) { return firstValueFrom(this.http.post<M.SessionDto[]>(`/api/sessions/${id}/unmerge`, {})); }
  deleteSession(id: number) { return firstValueFrom(this.http.delete<void>(`/api/sessions/${id}`)); }
  displayConfig(id: number) { return firstValueFrom(this.http.get<M.DisplayConfigDto>(`/api/sessions/${id}/display-config`)); }

  /* Attendance */
  getAttendances(sessionId: number) { return firstValueFrom(this.http.get<M.AttendanceDto[]>(`/api/sessions/${sessionId}/attendances`)); }
  decideAttendance(sessionId: number, attId: number, decision: string, note?: string) { return firstValueFrom(this.http.patch<M.AttendanceDto>(`/api/sessions/${sessionId}/attendances/${attId}`, { decision, note })); }
  manualAttendance(sessionId: number, studentNo: string, note?: string, excused = false) { return firstValueFrom(this.http.post<M.AttendanceDto>(`/api/sessions/${sessionId}/attendances/manual`, { studentNo, note, excused })); }
  bulkAttendance(sessionId: number, studentNumbers: string[], note?: string, excused = false) { return firstValueFrom(this.http.post<M.BulkAttendanceResult>(`/api/sessions/${sessionId}/attendances/bulk`, { studentNumbers, note, excused })); }
  deleteAttendance(sessionId: number, attId: number) { return firstValueFrom(this.http.delete<void>(`/api/sessions/${sessionId}/attendances/${attId}`)); }
  getAttempts(sessionId: number, state = 'REJECTED') { return firstValueFrom(this.http.get<M.AttemptDto[]>(`/api/sessions/${sessionId}/attempts`, { params: { state } })); }

  /* Calibration */
  getCalibrationRuns(sessionId: number) { return firstValueFrom(this.http.get<M.CalibrationRunDto[]>(`/api/sessions/${sessionId}/calibration-runs`)); }
  createCalibrationRun(sessionId: number, data: Record<string, unknown>) { return firstValueFrom(this.http.post<M.CalibrationRunDto>(`/api/sessions/${sessionId}/calibration-runs`, data)); }
  deleteCalibrationRun(sessionId: number, runId: number) { return firstValueFrom(this.http.delete<void>(`/api/sessions/${sessionId}/calibration-runs/${runId}`)); }
  reevaluate(sessionId: number) { return firstValueFrom(this.http.post<{ updated: number }>(`/api/sessions/${sessionId}/reevaluate`, {})); }

  /* Exams (docs/11-EXAMS.md) */
  getExams(courseId: number | string) { return firstValueFrom(this.http.get<M.ExamSummaryDto[]>(`/api/courses/${courseId}/exams`)); }
  createExam(courseId: number | string, e: M.ExamRequest) { return firstValueFrom(this.http.post<M.ExamDto>(`/api/courses/${courseId}/exams`, e)); }
  getExam(id: number | string) { return firstValueFrom(this.http.get<M.ExamDto>(`/api/exams/${id}`)); }
  updateExam(id: number | string, e: M.ExamRequest) { return firstValueFrom(this.http.put<M.ExamDto>(`/api/exams/${id}`, e)); }
  publishExam(id: number | string, published: boolean) { return firstValueFrom(this.http.post<M.ExamDto | null>(`/api/exams/${id}/${published ? 'publish' : 'unpublish'}`, {})); }
  deleteExam(id: number | string) { return firstValueFrom(this.http.delete<void>(`/api/exams/${id}`)); }
  getExamResults(examId: number | string) { return firstValueFrom(this.http.get<M.ExamResultDto[]>(`/api/exams/${examId}/results`)); }
  saveExamResult(examId: number | string, studentNo: string, r: M.ExamResultRequest) { return firstValueFrom(this.http.put<M.ExamResultDto>(`/api/exams/${examId}/results/${encodeURIComponent(studentNo)}`, r)); }
  deleteExamResult(examId: number | string, studentNo: string) { return firstValueFrom(this.http.delete<void>(`/api/exams/${examId}/results/${encodeURIComponent(studentNo)}`)); }
  getExamDrafts(examId: number | string) { return firstValueFrom(this.http.get<M.ExamDraftDto[]>(`/api/exams/${examId}/drafts`)); }
  saveExamDraft(examId: number | string, studentNo: string, sheet: unknown) { return firstValueFrom(this.http.put<M.ExamDraftSavedDto>(`/api/exams/${examId}/drafts/${encodeURIComponent(studentNo)}`, sheet)); }
  deleteExamDraft(examId: number | string, studentNo: string) { return firstValueFrom(this.http.delete<void>(`/api/exams/${examId}/drafts/${encodeURIComponent(studentNo)}`)); }
  getExamAnalysis(examId: number | string) { return firstValueFrom(this.http.get<M.ExamAnalysisDto>(`/api/exams/${examId}/analysis`)); }
  examCsvUrl(examId: number | string) { return `/api/exams/${examId}/results.csv`; }
  notifyExam(examId: number | string, r: M.ExamNotifyRequest) { return firstValueFrom(this.http.post<M.ExamNotifyResult>(`/api/exams/${examId}/notify`, r)); }
  getCourseLearning(courseId: number | string) { return firstValueFrom(this.http.get<M.CourseLearningDto>(`/api/courses/${courseId}/learning`)); }
  getStudentLearning(courseId: number | string, studentNo: string) { return firstValueFrom(this.http.get<M.StudentLearningDto>(`/api/courses/${courseId}/learning/students/${encodeURIComponent(studentNo)}`)); }
  getCourseNotes(courseId: number | string, filter: { studentNo?: string; topic?: string; examId?: number } = {}) {
    let params = new HttpParams();
    if (filter.studentNo) params = params.set('studentNo', filter.studentNo);
    if (filter.topic) params = params.set('topic', filter.topic);
    if (filter.examId != null) params = params.set('examId', filter.examId);
    return firstValueFrom(this.http.get<M.CourseNoteDto[]>(`/api/courses/${courseId}/notes`, { params }));
  }
  createCourseNote(courseId: number | string, n: M.CourseNoteRequest) { return firstValueFrom(this.http.post<M.CourseNoteDto>(`/api/courses/${courseId}/notes`, n)); }
  updateCourseNote(id: number, n: M.CourseNoteRequest) { return firstValueFrom(this.http.put<M.CourseNoteDto>(`/api/notes/${id}`, n)); }
  deleteCourseNote(id: number) { return firstValueFrom(this.http.delete<void>(`/api/notes/${id}`)); }
  getExamTransfer(examId: number | string) { return firstValueFrom(this.http.get<M.TransferDto>(`/api/exams/${examId}/transfer`)); }
  saveExamPairs(examId: number | string, r: M.PairsRequest) { return firstValueFrom(this.http.put<M.TransferDto>(`/api/exams/${examId}/pairs`, r)); }

  /* Public */
  getPublicSession(code: string) { return firstValueFrom(this.http.get<M.PublicSessionDto>(`/api/public/sessions/${encodeURIComponent(code)}`)); }
  startCheckin(sessionCode: string, studentNo: string, client: Record<string, unknown>) { return firstValueFrom(this.http.post<M.CheckinStartResponse>('/api/public/checkins', { sessionCode, studentNo, client })); }
  syncCheckin(attemptId: string, offsetMs: number, rttMs: number) { return firstValueFrom(this.http.post<void>(`/api/public/checkins/${attemptId}/sync`, { offsetMs, rttMs })); }
  scanCheckin(attemptId: string, data: Record<string, unknown>) { return firstValueFrom(this.http.post<M.ScanResponse>(`/api/public/checkins/${attemptId}/scans`, data)); }
  uploadFrame(attemptId: string, frame: Blob, seq: number) {
    const fd = new FormData(); fd.append('frame', frame, 'frame.jpg'); fd.append('seq', String(seq));
    return firstValueFrom(this.http.post<void>(`/api/public/checkins/${attemptId}/frame`, fd));
  }
  uploadSelfie(attemptId: string, selfie: Blob) {
    const fd = new FormData(); fd.append('selfie', selfie, 'selfie.jpg');
    return firstValueFrom(this.http.post<void>(`/api/public/checkins/${attemptId}/selfie`, fd));
  }
  bleNonce(attemptId: string) { return firstValueFrom(this.http.post<M.BleNonceResponse>(`/api/public/checkins/${attemptId}/ble-nonce`, {})); }
  bleVerify(attemptId: string, response: string) { return firstValueFrom(this.http.post<M.BleVerifyResponse>(`/api/public/checkins/${attemptId}/ble`, { response })); }
  completeCheckin(attemptId: string, data: Record<string, unknown>) { return firstValueFrom(this.http.post<M.CompleteResponse>(`/api/public/checkins/${attemptId}/complete`, data)); }

  /* Time */
  getServerTime() { return firstValueFrom(this.http.get<{ serverTime: number }>('/api/public/time', { headers: { 'Cache-Control': 'no-store' } })); }
}
