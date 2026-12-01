/// Question-pool UI texts, the same as the web client's `pool-messages.ts`: short, simple English for students
/// (the course language), with Turkish added next to it where the web client has it ("English / Türkçe").
/// Arrows and check marks of the web texts are icons here (the bundled fonts have no symbols).
library;

import '../../ui/widgets.dart' show Tone;

abstract final class Pm {
  static const appName = 'Question Pool';
  static const loading = 'Loading…';

  /// Status → (label, tone).
  static (String, Tone) status(String status) => switch (status) {
        'PENDING' => ('Waiting for approval', Tone.warning),
        'NEEDS_REVISION' => ('Needs changes', Tone.warning),
        'APPROVED' => ('Approved', Tone.success),
        'REJECTED' => ('Rejected', Tone.danger),
        _ => (status, Tone.neutral),
      };
}

abstract final class PmNav {
  static const chapters = 'Chapters';
  static const mine = 'My questions';
  static const review = 'Review';
  static const students = 'Students';
  static const flags = 'Flags';
  static const exams = 'Exams';
  static const chapterTexts = 'Chapter texts';
  static const agent = 'AI agent';
  static const agentTitle = 'Connect your AI agent with MCP / Yapay zekâ ajanını bağla';
  static const nicknameTitle = 'Other students see this name, not your real name';
  static const backToCourse = 'Course page / Ders sayfası';
  static const home = 'SIS home / Ana sayfa';
  static const menu = 'Question pool menu / Soru havuzu menüsü';
}

abstract final class PmAi {
  static const running = 'The automatic check is running. It takes about half a minute…';
  static const failed = 'The automatic check did not work this time. The instructor still sees your question.';
  static const title = 'Automatic check:';
  static const ok = 'looks good';
  static const improve = 'please improve';
  static const disclaimer = '(made by AI, it can be wrong; the instructor decides)';
  static const keyWrong = 'The marked answer may be wrong. Check your key.';
  static const keyUnsure = 'The check is not sure that the marked answer is correct.';
  static String duplicate(String ids) => 'Maybe the same as question $ids. Find it in the chapter list and compare.';
  static const simpler = 'Simpler English for the question text:';
}

abstract final class PmThread {
  static const title = 'Discussion';
  static const intro = 'Ask what you did not understand, or explain how you thought. You can write in Turkish. Be kind: everybody is learning.';
  static const empty = 'No comments yet. Be the first.';
  static const wrote = 'wrote this question';
  static const you = 'you';
  static const reply = 'Reply';
  static const hide = 'Hide';
  static const replyTo = 'Reply to';
  static const cancel = 'cancel';
  static const placeholder = 'Write a comment or a question…';
  static const send = 'Send';
  static const askAi = 'Send and ask the AI helper';
  static const thinking = 'The AI helper is thinking…';
  static const aiNote = 'The AI helper answers from the chapter text. It can make mistakes; ask the instructor when you are not sure.';
  static const hideConfirm = 'Hide this comment from students?';
}

abstract final class PmHome {
  static const title = 'Chapters';
  static const howTitle = 'How it works:';
  static String how(int n) =>
      'read the chapter, write $n questions for each chapter, then answer the questions of other students and talk about them. The midterm questions come from this pool.';
  static const nickname = 'Other students see your nickname';
  static const nicknameEnd = ', not your real name.';
  static const closed = 'Closed for new questions';
  static const myQuestions = 'My questions';
  static String answered(int a, int n) => 'Answered $a of $n';
  static const correct = 'Correct';
  static String approved(int n) => '$n approved questions';
  static const noText = 'No chapter text yet';
  static const empty = 'No chapters yet.';
}

abstract final class PmChapter {
  static const title = 'Chapter';
  static const read = '1. Read the chapter';
  static String questions(int n) => '2. Questions ($n)';
  static const language = 'Language:';
  static const notReady = 'The chapter text is not ready in this language yet.';
  static const toQuestions = 'Go to the questions';
  static const all = 'All';
  static const todo = 'Not answered';
  static const mine = 'Mine';
  static const write = 'Write a question';
  static String wrote(int m, int n) => 'You wrote $m of $n questions for this chapter.';
  static const closed = 'This chapter is closed for new questions.';
  static const readFirst = 'Read the list before you write, so you do not ask the same thing again.';
  static const topicsTitle = 'Topics in this chapter / Bu bölümün konuları';
  static const topicQuestions = 'Questions / Sorular';
  static const filteredBy = 'Topic / Konu:';
  static const clearFilter = 'Show all questions / Tüm sorular';
  static const empty = 'No questions here yet.';
  static const by = 'by';
  static const notAnswered = 'Not answered';
  static const right = 'Correct';
  static const wrong = 'Wrong';
}

abstract final class PmForm {
  static const titleNew = 'Write a question';
  static const titleEdit = 'Change the question';
  static const goodTitle = 'What is a good question?';

  /// (text, bold word, text) pieces of the five tips.
  static const tips = [
    ('It asks ', 'one', ' thing from this chapter, in short and clear English.'),
    ('It makes the reader ', 'think', ': use a small example or situation. Do not only ask for a definition.'),
    ('Exactly ', 'one', ' option is correct. The three wrong options look possible to someone who did not study.'),
    ('No "all of the above" and no "none of the above".', '', ''),
    ('You explain why each wrong option is wrong. This is the part where you learn the most.', '', ''),
  ];
  static const stem = 'Question text';
  static const options = 'Options';
  static const optionsHint = 'Write four options, choose the correct one, and give a reason for every option.';
  static const isCorrect = 'This is the correct answer';
  static const option = 'Option';
  static const whyAny = 'Why is this correct or wrong?';
  static const whyCorrect = 'Why is this correct?';
  static const whyWrong = 'Why is this wrong?';
  static const reference = 'Where is this in the course?';
  static const referenceHint = 'For example: "Week 7, slide 12" or the section name in the chapter text';
  static const save = 'Save changes';
  static const send = 'Send the question';
  static const after = 'After you send it, an automatic check gives you feedback. Then the instructor approves it.';
  static const topics = 'Topics / Konular';
  static const topicsHint = '(optional) the sections of the chapter text that the question asks about';
  static const incomplete = 'Fill in every field and choose the correct answer. / Tüm alanları doldurun ve doğru cevabı seçin.';
}

abstract final class PmQuestion {
  static String title(int id) => 'Question #$id';
  static const back = 'Questions of this chapter';
  static const mine = 'Mine';
  static const by = 'by';
  static const pending = 'Your question waits for the instructor. You can still change it.';
  static const revise = 'The instructor asks for changes:';
  static const rejected = 'Rejected:';
  static const rejectedEnd = ' You can write a new question for this chapter.';
  static const approved = 'Approved. Other students can answer it now. Follow the discussion below.';
  static const answer = 'Answer';
  static const onlyOnce = 'You can answer only one time. After that you see the correct answer and the discussion.';
  static const correctBang = 'Correct!';
  static const notCorrect = 'Not correct.';
  static String youChose(String m, String c) => 'You chose $m. The correct answer is $c.';
  static const correct = 'correct';
  static const yourAnswer = 'your answer';
  static const reasonsBy = 'The reasons above are written by the student who wrote the question. Course reference:';
  static const explanation = 'Explanation';
  static const explanationBy = '(written by AI from the chapter text)';
  static const next = 'Next question';
  static const change = 'Change';
  static const delete = 'Delete';
  static const report = 'Report a problem';
  static const thanks = 'Thank you. The instructor will look at it.';
  static const deleteConfirm = 'Delete this question? You cannot undo this.';
  static const topics = 'Topics / Konular';
  static const flagPrompt = 'What is wrong with this question? (for example: the marked answer is wrong, two options are correct)';
}

abstract final class PmMine {
  static const title = 'My questions';
  static const empty = 'You have no questions yet. Open a chapter, read it, and write your first question.';
  static const emptyLink = 'Chapters';
  static const running = 'Automatic check is running…';
  static String answers(int n) => '$n answers';
  static const instructor = 'Instructor:';
}

abstract final class PmReview {
  static const title = 'Review questions';
  static const statuses = [('PENDING', 'Waiting'), ('NEEDS_REVISION', 'Sent back'), ('APPROVED', 'Approved'), ('REJECTED', 'Rejected')];
  static const allChapters = 'All chapters';
  static const nothing = 'Nothing here.';
  static const week = 'Week';
  static String answeredCorrectly(int c, int a) => '$c/$a answered correctly';
  static String openFlags(int n) => '$n open flags';
  static const reference = 'Reference:';
  static const noCheck = 'No automatic check (the AI key is not set).';
  static const explanation = 'AI explanation shown to students:';
  static const lastNote = 'Your last note:';
  static const notePlaceholder = "Note for the student (needed for 'Send back' and 'Reject')";
  static const approve = 'Approve';
  static const sendBack = 'Send back';
  static const reject = 'Reject';
  static const editText = 'Edit text';
  static const open = 'Open';
  static const topics = 'Topics:';
  static const noTopics = 'No topics linked.';
  static const editTopics = 'Edit topics';
  static const saveTopics = 'Save topics';
  static const cancel = 'Cancel';
  static const rerunCheck = 'Run check again';
  static const rerunExplain = 'Write explanation again';
  static String questionError(int id, String message) => 'Question #$id: $message';
}

abstract final class PmStudents {
  static const title = 'Students and participation';
  static const student = 'Student';
  static const no = 'No';
  static const nickname = 'Nickname';
  static const questions = 'Questions';
  static const questionsTitle = 'Questions written / approved';
  static const chapters = 'Chapters';
  static const chaptersTitle = 'Chapters with at least one question';
  static const answers = 'Answers';
  static const answersTitle = 'Answered / correct';
  static const comments = 'Comments';
  static const flags = 'Flags';
  static const lastLogin = 'Last login';
  static const never = 'never';
  static const empty = 'No students yet. Add students on the course page. / Öğrencileri ders sayfasından ekleyin.';
  static const rosterLink = 'Manage the class list on the course page / Öğrenci listesi ders sayfasında';
}

abstract final class PmStudent {
  static const title = 'Student';
  static const nickname = 'nickname';
  static const lastLogin = 'last login';
  static String written(int n) => 'Questions written ($n)';
  static const byChapter = 'Answers by chapter';
  static const noAnswers = 'No answers yet.';
  static const week = 'Week';
  static const answered = 'Answered';
  static const correct = 'Correct';
  static String comments(int n) => 'Comments ($n)';
  static const on = 'on';
  static const hidden = 'hidden';
  static String flags(int n) => 'Problems reported ($n)';
}

abstract final class PmChapters {
  static const title = 'Chapter texts';
  static const intro =
      'Students read these texts before they write questions, and the AI uses the English text for its checks and explanations. The format is Markdown. Do not put lab answers here.';
  static String chars(int en, int tr) => 'EN $en characters · TR $tr characters';
  static const open = 'open';
  static const closed = 'closed';
  static const number = 'Number / Hafta';
  static const titleLabel = 'Title';
  static const canSend = 'Students can send new questions';
  static const en = 'English text';
  static const tr = 'Turkish text';
  static const loadFile = 'Load from a file (.md, .txt) / Dosyadan yükle';
  static const save = 'Save';
  static const saved = 'Saved.';
  static const delete = 'Delete chapter / Bölümü sil';
  static String deleteConfirm(String t) => 'Delete the chapter "$t"? / "$t" bölümü silinsin mi?';
  static String topics(int n) => 'Topics ($n) / Konular';
  static const noTopics = 'No topics yet. / Henüz konu yok.';
  static const topicsHint =
      'Topics come from the numbered "## N. Title" headings of the chapter texts. / Konular bölüm metinlerindeki numaralı "## N. Başlık" başlıklarından gelir.';
  static const sync = 'Sync from headings / Başlıklardan güncelle';
  static String synced(int n) => '$n topics. / $n konu.';
  static const topicNo = 'No';
  static const topicEn = 'English title';
  static const topicTr = 'Türkçe başlık';
  static const newTitle = 'Add a chapter / Bölüm ekle';
  static const create = 'Add / Ekle';
  static const empty = 'No chapters yet. / Henüz bölüm yok.';
}

abstract final class PmFlags {
  static const title = 'Problems reported by students';
  static const empty = 'No reports.';
  static const done = 'Done';
  static const open = 'Open';
  static const on = 'On';
  static const edit = 'Edit the question';
  static const markDone = 'Mark as done';
}

abstract final class PmExams {
  static const title = 'Exams';
  static const intro =
      'An exam is a random draw from the approved questions. Every form (A, B, …) has the same questions; the order of the questions inside a chapter and the order of the options are different in each form.';
  static String meta(int q, int f, String made) => '$q questions · $f forms · made $made';
  static const newTitle = 'Make a new exam';
  static const titleLabel = 'Title';
  static String defaultTitle(String code) => '$code Midterm 1';
  static const fromEach = 'Questions from each chapter';
  static const chapter = 'Chapter';
  static const approved = 'Approved in pool';
  static const take = 'Take';
  static const total = 'Total';
  static const forms = 'Number of forms';
  static const skipFlagged = 'Do not use questions that have an open problem report';
  static const draw = 'Draw the questions';
}

abstract final class PmExam {
  static const title = 'Exam';
  static String meta(int q, int f) => '$q questions · $f forms';
  static const print = 'Print';
  static const printHint = 'Opens a print page with the form as a PDF.';
  static const form = 'Form';
  static const key = 'Key';
  static const reprint = 'If you swap, remove or edit a question after printing, print every form and key again: the order changes.';
  static const questions = 'Questions';
  static const orderHint = 'Options are shown in the order the student wrote them. The printed forms shuffle them.';
  static const week = 'Week';
  static String openReports(int n) => '$n open reports';
  static const notApproved = 'not approved any more';
  static const swap = 'Swap for another';
  static const remove = 'Remove';
  static const editText = 'Edit text';
  static const open = 'Open';
  static const deleteExam = 'Delete this exam';
  static const removeConfirm = 'Take this question out of the exam?';
  static const deleteConfirm = 'Delete this exam? The questions stay in the pool.';
}

abstract final class PmPrint {
  static const printBtn = 'Print or save as PDF';
  static const downloadBtn = 'Download the PDF / PDF indir';
  static const shareBtn = 'Share the PDF / PDF paylaş';
  static const back = 'Back to the exam';
  static const keyTitle = 'Answer key, Form';
  static const keyNote = 'Instructor copy. Do not give this page to students.';
  static const name = 'Name:';
  static const studentNo = 'Student no:';
  static const signature = 'Signature:';
  static String intro(int n) => '$n questions. Each question has one correct answer. Circle one letter.';
}
