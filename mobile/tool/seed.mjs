// Demo data for the test stack, created through the public API as the dev administrator (admin / admin123).
// All names, numbers and addresses are made up (example.edu). Prints the ids the tour needs as JSON.
const BASE = process.env.BASE || 'http://app:8080';

function client() {
  const jar = new Map();
  const cookieHeader = () => [...jar].map(([k, v]) => `${k}=${v}`).join('; ');
  async function call(method, path, body) {
    const headers = { Accept: 'application/json', Cookie: cookieHeader() };
    if (body !== undefined) headers['Content-Type'] = 'application/json';
    if (method !== 'GET' && jar.has('XSRF-TOKEN')) headers['X-XSRF-TOKEN'] = jar.get('XSRF-TOKEN');
    const res = await fetch(BASE + path, { method, headers, body: body === undefined ? undefined : JSON.stringify(body) });
    for (const c of res.headers.getSetCookie()) {
      const [kv] = c.split(';');
      const i = kv.indexOf('=');
      const value = kv.slice(i + 1);
      if (value) jar.set(kv.slice(0, i), value); else jar.delete(kv.slice(0, i));
    }
    const text = await res.text();
    if (!res.ok) throw new Error(`${method} ${path} → ${res.status} ${text.slice(0, 300)}`);
    return text ? JSON.parse(text) : null;
  }
  return {
    get: p => call('GET', p), post: (p, b = {}) => call('POST', p, b), put: (p, b = {}) => call('PUT', p, b),
    patch: (p, b = {}) => call('PATCH', p, b),
    async login(username, password) { await call('GET', '/api/auth/csrf'); return call('POST', '/api/auth/login', { username, password }); },
  };
}

const NAMES = ['Ada Yıldız', 'Bora Çelik', 'Ceren Aksoy', 'Deniz Şahin', 'Ece Öztürk', 'Fırat Güneş', 'Gül Işık', 'Hakan Ünal',
  'İpek Doğan', 'Kaan Özgür', 'Lale Çınar', 'Mert Ağaç'];
const students = NAMES.map((name, i) => ({ no: `2026${String(i + 1).padStart(4, '0')}`, name, email: `ogrenci${i + 1}@example.edu` }));

const admin = client();
await admin.login('admin', 'admin123');

/** The ids the tour opens, looked up through the API (so a second run on a seeded database reports them too). */
async function describe(courseId) {
  let sessions = await admin.get(`/api/sessions?courseId=${courseId}`);
  // Sessions close themselves when their time is up: keep one open for the tour.
  if (!sessions.some(x => x.status === 'OPEN') && sessions.length > 1) {
    await admin.post(`/api/sessions/${Math.max(...sessions.map(x => x.id))}/reopen`, { minutes: 60 });
    sessions = await admin.get(`/api/sessions?courseId=${courseId}`);
  }
  const exams = await admin.get(`/api/courses/${courseId}/exams`);
  const chapters = await admin.get(`/api/pool/courses/${courseId}/chapters`);
  const roster = await admin.get(`/api/courses/${courseId}/roster`);
  const topics = await admin.get(`/api/pool/courses/${courseId}/topics`);
  const approved = await admin.get(`/api/pool/courses/${courseId}/staff/questions?status=APPROVED`);
  const pending = await admin.get(`/api/pool/courses/${courseId}/staff/questions?status=PENDING`);
  const poolExams = await admin.get(`/api/pool/courses/${courseId}/staff/exams`);
  const byNo = [...roster].sort((a, b) => a.studentNo.localeCompare(b.studentNo));
  return {
    courseId,
    openSession: sessions.find(x => x.status === 'OPEN')?.id, openCode: sessions.find(x => x.status === 'OPEN')?.code, closedSession: sessions.find(x => x.status === 'CLOSED')?.id,
    examId: exams.find(x => x.published)?.id, draftExamId: exams.find(x => !x.published && x.title.startsWith('Kısa'))?.id,
    chapters: chapters.map(c => c.id), questionIds: approved.map(x => x.id).sort((a, b) => a - b), pendingIds: pending.map(x => x.id),
    poolExamId: poolExams[0]?.id, studentPersonId: byNo[0]?.personId, topicId: topics[0]?.id,
  };
}

const existing = (await admin.get('/api/courses')).find(c => c.code === 'DEMO 101');
if (existing) { console.log(JSON.stringify(await describe(existing.id))); process.exit(0); }

const course = await admin.post('/api/courses', { code: 'DEMO 101', name: 'Yazılım Testine Giriş', term: '2026G', language: 'tr', attendanceEnabled: true, poolEnabled: true });
await admin.put(`/api/courses/${course.id}`, { poolEnabled: true, attendanceEnabled: true, questionsPerChapter: 2, askAiPerDay: 5 });
await admin.post(`/api/courses/${course.id}/roster/import`, { text: students.map(s => `${s.no}, ${s.name}, ${s.email}`).join('\n'), mode: 'MERGE' });
await admin.post('/api/courses', { code: 'DEMO 202', name: 'Veri Yapıları', term: '2026G', language: 'tr', attendanceEnabled: true, poolEnabled: false });

// Two students get passwords so the tour can sign in as a student without the mailed link.
const roster = (await admin.get(`/api/courses/${course.id}/roster`)).sort((a, b) => a.studentNo.localeCompare(b.studentNo));
for (const [i, r] of roster.slice(0, 2).entries()) {
  await admin.patch(`/api/admin/persons/${r.personId}`, { username: `ogrenci${i + 1}`, password: 'ogrenci123' });
}
await admin.post(`/api/courses/${course.id}/staff`, { email: 'asistan@example.edu', fullName: 'Selin Kaya', role: 'ASSISTANT' });

/* Attendance: one closed session, one open */
const s1 = await admin.post('/api/sessions', { courseId: course.id, title: '1. hafta — Giriş', durationMinutes: 15 });
await admin.post(`/api/sessions/${s1.id}/open`);
await admin.post(`/api/sessions/${s1.id}/attendances/bulk`, { studentNumbers: students.slice(0, 9).map(s => s.no) });
await admin.post(`/api/sessions/${s1.id}/attendances/manual`, { studentNo: students[9].no, note: 'Sağlık raporu', excused: true });
await admin.post(`/api/sessions/${s1.id}/close`);
const s1b = await admin.post('/api/sessions', { courseId: course.id, title: '1. hafta — Giriş', durationMinutes: 15 });
await admin.post(`/api/sessions/${s1b.id}/open`);
await admin.post(`/api/sessions/${s1b.id}/attendances/bulk`, { studentNumbers: students.slice(5, 12).map(s => s.no) });
await admin.post(`/api/sessions/${s1b.id}/close`);
const s2 = await admin.post('/api/sessions', { courseId: course.id, title: '2. hafta — Kapsama ölçütleri', durationMinutes: 20 });
await admin.post(`/api/sessions/${s2.id}/open`);
await admin.post(`/api/sessions/${s2.id}/attendances/bulk`, { studentNumbers: students.slice(2, 8).map(s => s.no), note: 'Elle eklendi' });

/* Question pool: chapters with numbered topic sections */
const doc = (n, lang) => lang === 'en'
  ? `# Week ${n}\n\nShort notes for the demo.\n\n## 1. Why we test\n\nTesting shows the **presence** of failures, never their absence.\n\n- fault, error, failure\n- cost of late detection\n\n## 2. Coverage criteria\n\nA criterion turns "enough tests" into a list of *test requirements*.\n\n\`\`\`\nif (a && b) { run(); }\n\`\`\`\n\n## 3. Infeasible requirements\n\nSome requirements cannot be satisfied by any input.\n`
  : `# ${n}. Hafta\n\nDemo için kısa notlar.\n\n## 1. Neden test ederiz\n\nTest, hataların **varlığını** gösterir; yokluğunu göstermez.\n\n- kusur, hata, arıza\n- geç fark etmenin maliyeti\n\n## 2. Kapsama ölçütleri\n\nBir ölçüt, "yeterli test"i *test gereksinimleri* listesine çevirir.\n\n\`\`\`\nif (a && b) { run(); }\n\`\`\`\n\n## 3. Sağlanamayan gereksinimler\n\nBazı gereksinimler hiçbir girdiyle sağlanamaz.\n`;
const chapters = [];
for (const [n, title] of [[1, 'Giriş ve temel kavramlar'], [2, 'Kapsama ölçütleri']]) {
  chapters.push((await admin.post(`/api/pool/courses/${course.id}/staff/chapters`, { number: n, title, doc_en: doc(n, 'en'), doc_tr: doc(n, 'tr'), open: true })).id);
}
const topics = await admin.get(`/api/pool/courses/${course.id}/topics`);
const q = (chapter, i, topicIds) => ({
  chapter_id: chapter, stem: `Örnek soru ${i}: Aşağıdakilerden hangisi test gereksinimini en iyi tanımlar?`,
  option_a: `Bir testin karşılaması gereken belirli bir öğe (${i})`, option_b: `Derleyicinin ürettiği bir uyarı (${i})`,
  option_c: `Kullanıcı arayüzündeki bir düğme (${i})`, option_d: `Veritabanındaki bir satır (${i})`, correct: 'A',
  rationale_a: 'Ölçüt, karşılanması gereken öğeleri test gereksinimi olarak tanımlar.', rationale_b: 'Uyarılar test gereksinimi değildir.',
  rationale_c: 'Arayüz öğeleri tek başına gereksinim sayılmaz.', rationale_d: 'Veri satırları gereksinim değildir.',
  reference: 'Ders notları, bölüm 2', topic_ids: topicIds,
});
const questionIds = [];
for (let i = 1; i <= 5; i++) {
  const chapter = chapters[i % 2];
  const t = topics.filter(x => x.chapter_id === chapter).slice(0, 1 + (i % 2)).map(x => x.id);
  const { id } = await admin.post('/api/pool/questions', q(chapter, i, t));
  questionIds.push(id);
  if (i <= 4) await admin.post(`/api/pool/courses/${course.id}/staff/questions/${id}/decision`, { action: 'APPROVE', note: '' });
}

// A student writes a question (stays pending), answers one, comments and reports another.
const student = client();
await student.login('ogrenci1', 'ogrenci123');
const mine = await student.post('/api/pool/questions', { ...q(chapters[0], 6, []), stem: 'Öğrenci sorusu: Kapsama ölçütü neyi ölçer, hangi ifade doğrudur?' });
await student.post(`/api/pool/questions/${questionIds[0]}/attempt`, { selected: 'A' });
await student.post(`/api/pool/questions/${questionIds[1]}/attempt`, { selected: 'C' });
await student.post(`/api/pool/questions/${questionIds[0]}/comments`, { body: 'B şıkkı neden yanlış, biraz daha açabilir misiniz?' });
await student.post(`/api/pool/questions/${questionIds[1]}/flag`, { reason: 'İki şık birbirine çok benziyor.' });
await admin.post(`/api/pool/questions/${questionIds[0]}/comments`, { body: 'Uyarı derleyiciden gelir; test gereksinimi ölçütten türetilir.' });

/* Exam with a group, options, explanation, topics; results; published */
const tIds = topics.slice(0, 3).map(t => t.id);
const exam = await admin.post(`/api/courses/${course.id}/exams`, {
  title: 'Ara Sınav 1', examDate: '2026-11-20',
  groups: [{ ref: 'g1', text: 'Aşağıdaki ifadeler için Doğru (D) / Yanlış (Y) işaretleyin.' }],
  questions: [
    { type: 'CHOICE', text: 'Test bir programın hatasız olduğunu kanıtlar mı?\n```\nassert(x > 0);\n```', maxPoints: 10, choiceLabels: 'ABCD', correctChoice: 'B', topicIds: [tIds[0]],
      options: [{ letter: 'A', text: 'Evet, her zaman', rationale: 'Test yokluğu kanıtlayamaz.' }, { letter: 'B', text: 'Hayır, yalnızca hataların varlığını gösterir', rationale: 'Doğru.' },
        { letter: 'C', text: 'Yalnızca birim testlerde', rationale: null }, { letter: 'D', text: 'Yalnızca %100 kapsama ile', rationale: null }],
      explanation: 'Test, hataların varlığını gösterebilir; yokluğunu gösteremez.' },
    { type: 'CHOICE', text: 'Hangisi bir kapsama ölçütüdür?', maxPoints: 10, choiceLabels: 'ABCD', correctChoice: 'C', topicIds: [tIds[1]] },
    { type: 'CHOICE', text: 'Her test gereksinimi sağlanabilir.', maxPoints: 5, choiceLabels: 'DY', correctChoice: 'Y', groupRef: 'g1', topicIds: [tIds[2]] },
    { type: 'CHOICE', text: 'Kapsama ölçütü test gereksinimlerini tanımlar.', maxPoints: 5, choiceLabels: 'DY', correctChoice: 'D', groupRef: 'g1', topicIds: [tIds[1]] },
    { type: 'OPEN', text: 'Kusur, hata ve arıza arasındaki farkı bir örnekle açıklayın.', maxPoints: 20, topicIds: [tIds[0]] },
  ],
});
const qs = exam.questions;
const sheets = ['BCYD', 'BCDD', 'ACYD', 'BAYY', 'BCYD', 'DCDD', 'B YD', 'BCYY', 'ACDD', 'BBYD'];
for (const [i, s] of students.slice(0, 10).entries()) {
  const answers = qs.map((qq, k) => qq.type === 'CHOICE'
    ? { questionId: qq.id, answer: sheets[i][k].trim() || null, points: sheets[i][k] === qq.correctChoice ? qq.maxPoints : 0 }
    : { questionId: qq.id, answer: null, points: [18, 12, 20, 8, 15, 5, 10, 16, 9, 14][i] });
  await admin.put(`/api/exams/${exam.id}/results/${s.no}`, { answers });
}
await admin.post(`/api/exams/${exam.id}/publish`);
const draftExam = await admin.post(`/api/courses/${course.id}/exams`, { title: 'Kısa Sınav 1', examDate: '2026-12-04',
  questions: [{ type: 'CHOICE', text: 'Taslak soru', maxPoints: 5, choiceLabels: 'ABCDE', correctChoice: 'E' }, { type: 'FREE', text: 'Proje notu', maxPoints: 10 }] });
const poolExam = await admin.post(`/api/pool/courses/${course.id}/staff/exams`, { title: 'Havuzdan deneme sınavı', forms: 2, counts: { [chapters[0]]: 1, [chapters[1]]: 2 } });

console.log(JSON.stringify(await describe(course.id)));
