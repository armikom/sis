/// The user guide for the AI agent (MCP), English and Turkish, for students and for course staff: the whole content of
/// the web client's `agent/agent-help.component.ts` as data. Text blocks are small HTML fragments (bold, code, lists,
/// links to "/agent" and to "#section"); the page decides how each kind of block looks.
library;

sealed class HelpBlock {
  const HelpBlock();
}

/// Paragraphs and lists (an HTML fragment). [small]: a muted side remark.
class Para extends HelpBlock {
  const Para(this.html, {this.small = false});
  final String html;
  final bool small;
}

/// A highlighted note. [warning]: amber instead of blue.
class Note extends HelpBlock {
  const Note(this.html, {this.warning = false});
  final String html;
  final bool warning;
}

/// Text to copy as it is (a command, a sentence for the agent).
class Code extends HelpBlock {
  const Code(this.code);
  final String code;
}

/// The steps for one app; shown collapsed.
class Steps extends HelpBlock {
  const Steps(this.title, this.steps, {this.subtitle});
  final String title;
  final String? subtitle;
  final List<String> steps;
}

/// Sentences to say to the agent; each one can be copied.
class Prompts extends HelpBlock {
  const Prompts(this.items);
  final List<String> items;
}

/// A short example conversation: (speaker, HTML).
class Chat extends HelpBlock {
  const Chat(this.lines);
  final List<(String, String)> lines;
}

class ToolRow {
  const ToolRow(this.area, this.tools, {this.flow = false, this.note});
  final String area;
  final List<String> tools;

  /// The tools are used one after the other (shown with arrows).
  final bool flow;
  final String? note;
}

/// "Area → tools" table.
class Tools extends HelpBlock {
  const Tools(this.rows);
  final List<ToolRow> rows;
}

/// Two-column table: (what you see, HTML of what to do).
class Pairs extends HelpBlock {
  const Pairs(this.headA, this.headB, this.rows);
  final String headA, headB;
  final List<(String, String)> rows;
}

class HelpSection {
  const HelpSection(this.id, this.title, this.blocks, {this.short});
  final String id;
  final String title;

  /// Label in the "on this page" list (the title when absent).
  final String? short;
  final List<HelpBlock> blocks;
}

String helpTitle(String lang) => lang == 'en' ? 'How to use the AI agent (MCP)' : 'Yapay zekâ ajanı (MCP) nasıl kullanılır?';

/// The sections in reading order; they are numbered by position (staff have no "progress" section).
List<HelpSection> helpSections({required String lang, required bool teacher}) => lang == 'en' ? _english(teacher) : _turkish(teacher);

const _studentTools = <List<String>>[
  ['list_courses', 'whoami', 'my_overview'],
  ['read_chapter', 'list_chapters', 'list_topics', 'read_topic'],
  ['my_exam_results', 'review_topics'],
  ['next_question', 'answer_question'],
  ['next_review_question', 'practice_answer'],
  ['get_progress', 'update_study_state', 'log_study_session'],
  ['my_questions', 'submit_question', 'revise_question', 'list_questions'],
  ['get_question', 'get_comments', 'post_comment', 'flag_question'],
];

const _teacherTools = <List<String>>[
  ['class_overview', 'student_detail', 'study_overview', 'import_students'],
  ['question_counts', 'list_questions_for_review', 'decide_question', 'edit_question', 'question_stats'],
  ['list_flags', 'resolve_flag', 'hide_comment'],
  ['course_roster', 'add_student', 'import_students'],
  ['create_chapter', 'update_chapter', 'set_chapter_open', 'list_topics', 'sync_topics', 'set_question_topics', 'topic_stats'],
  [
    'list_exams', 'get_exam', 'create_exam', 'create_exam_from_pool', 'add_exam_question', 'update_exam_question',
    'set_exam_question_topics', 'remove_exam_question', 'exam_results', 'save_exam_result', 'exam_analysis', 'publish_exam', //
  ],
  [
    'list_sessions', 'create_session', 'open_session', 'close_session', 'session_attendances', 'decide_attendance',
    'add_attendance', 'attendance_report', 'student_attendance', 'session_export', //
  ],
  ['list_courses', 'whoami', 'list_chapters', 'read_chapter', 'list_questions', 'get_question', 'get_comments', 'post_comment'],
];

Tools _toolTable(bool teacher, List<String> areas, {String? firstAnswerNote, String? practiceNote}) {
  final tools = teacher ? _teacherTools : _studentTools;
  return Tools([
    for (var i = 0; i < tools.length; i++)
      ToolRow(
        areas[i],
        tools[i],
        flow: !teacher && (i == 3 || i == 4),
        note: teacher ? null : (i == 3 ? firstAnswerNote : (i == 4 ? practiceNote : null)),
      ),
  ]);
}

/* =====================================================================  ENGLISH  ===== */

List<HelpSection> _english(bool teacher) => [
      HelpSection('what', 'What is it?', [
        Para('<p><strong>MCP</strong> (Model Context Protocol) lets an AI app talk to this site. After you connect it, you do not '
            'copy and paste anything: the agent itself ${teacher ? 'reads the course for you — roster, chapter texts and topics, the question pool, exams and results, attendance — '
                'answers your questions about it and, when you say so, changes it: edits a chapter, approves questions, builds or edits an exam, enters results, opens an attendance session.' : 'reads the chapter texts and topics, asks you questions from the pool, checks your answers, goes through your exam '
                'results with you and remembers what you studied.'}</p>'),
        if (!teacher)
          const Para('<p>The exams of a pool course are made of approved questions from its pool. So studying the pool with an agent is real exam practice.</p>'),
      ]),
      const HelpSection('need', 'What you need', [
        Para('<ul>'
            '<li>An AI app that supports MCP: <strong>Claude Code</strong>, <strong>Claude Desktop</strong>, <strong>VS Code</strong> '
            '(GitHub Copilot, agent mode), <strong>Cursor</strong>, <strong>Codex CLI</strong> or <strong>Gemini CLI</strong>. '
            'Free plans usually work, with daily limits.</li>'
            '<li>Your personal <strong>token</strong> from the <a href="/agent">AI agent</a> page. It is like a password: it says to the site "this is me".</li>'
            '<li>A computer. MCP apps do not run on a phone.</li>'
            '</ul>'),
        Note('The claude.ai web site and the ChatGPT web site cannot connect: they need a different login method (OAuth). Use one of the apps above.', warning: true),
      ]),
      HelpSection('setup', 'Set up in three steps', short: 'Set up', [
        Para('<ol>'
            '<li>Open <a href="/agent">AI agent</a> and press <strong>Create my token</strong>. Copy it now: it is shown only once.</li>'
            '<li>On the same page, choose your app and copy the ready text. Your token is already inside it. Put it where the page says '
            '(see <a href="#clients">steps for each app</a>).</li>'
            '<li>Restart the app and write the sentence below. The agent must answer with your nickname and your courses'
            '${teacher ? ' (with your role in each)' : ''}. Done.</li>'
            '</ol>'),
        const Code('Call whoami from sis.'),
        const Para('<p>Lost the token, or a friend saw it? Press <strong>Create a new token</strong>. The old token stops working at once. '
            'Then put the new token in your app.</p>', small: true),
      ]),
      HelpSection('clients', 'Steps for each app', [
        Steps('Claude Code', subtitle: 'terminal', [
          'Copy the <code>claude mcp add …</code> command from the AI agent page and run it in a terminal.',
          'Start <code>claude</code>. Write <code>/mcp</code>: <em>sis</em> must be "connected".',
          'Prompts appear as commands, for example <code>${teacher ? '/sis:weekly_report' : '/sis:study_chapter'}</code> '
              '(the exact name can differ a little between versions; type <code>/</code> and look for sis).',
        ]),
        const Steps('Claude Desktop', [
          'Install <a href="https://nodejs.org">Node.js</a> (LTS) first.',
          'Claude Desktop → <em>Settings → Developer → Edit Config</em>. This opens <code>claude_desktop_config.json</code>.',
          'Paste the text from the AI agent page. If the file already has <code>"mcpServers"</code>, add only the <code>"sis"</code> part inside it.',
          'Quit Claude Desktop fully and open it again. The tools icon in the chat box shows <em>sis</em>.',
        ]),
        const Steps('VS Code', subtitle: 'GitHub Copilot', [
          'Command palette → <em>MCP: Open User Configuration</em> (or create <code>.vscode/mcp.json</code> in a folder).',
          'Paste the text from the AI agent page and press <em>Start</em> above <code>sis</code>.',
          'Open Copilot Chat, choose <strong>Agent</strong> mode, and check the tools list.',
        ]),
        const Steps('Cursor', [
          'Open <code>~/.cursor/mcp.json</code> (Settings → MCP → Add new server opens it).',
          'Paste the text from the AI agent page and save. <em>sis</em> must show a green dot.',
        ]),
        const Steps('Codex CLI', [
          'Add the <code>[mcp_servers.sis]</code> part to <code>~/.codex/config.toml</code>.',
          'Set the token in your shell: <code>export SIS_TOKEN="qp_…"</code> (put it in <code>~/.zshrc</code> or <code>~/.bashrc</code> to keep it).',
          'Start <code>codex</code> and write <code>/mcp</code> to see the server.',
        ]),
        const Steps('Gemini CLI', [
          'Add the text to <code>~/.gemini/settings.json</code> (inside <code>"mcpServers"</code>).',
          'Start <code>gemini</code> and write <code>/mcp</code> to see the tools.',
        ]),
      ]),
      HelpSection('first', 'Your first session', short: 'First session', teacher ? _firstTeacherEn : _firstStudentEn),
      HelpSection('tools', 'What the agent can do', [
        const Note('One token works for all your SIS courses. <code>list_courses</code> shows them, and the other tools take a <code>course</code> '
            'argument (the course code, for example <code>SENG 403</code>). Tell the agent which course you mean, or say it once at the start: '
            '"We work on course X today."'),
        _toolTable(
          teacher,
          teacher
              ? const ['Participation', 'Review', 'Reports', 'Roster', 'Chapters, topics', 'Exams', 'Attendance', 'Shared']
              : const ['Courses', 'Learn', 'Exams', 'Answer new questions', 'Practise again', 'Progress', 'Your questions', 'Discussion'],
          firstAnswerNote: 'first answer, counts',
          practiceNote: 'does not change the first answer',
        ),
        const Para('<p>The agent cannot delete people, roster entries, exams or sessions. Use the web site for those. Tools that change something ask you first.</p>',
            small: true),
      ]),
      if (!teacher)
        const HelpSection('progress', 'How your progress is kept', short: 'Your progress', [
          Para('<p>Your progress is saved on the site, not in the AI app. You can continue tomorrow, on another computer, or with another app.</p>'
              '<ul>'
              '<li><strong>First answers</strong>: the answers that count (the same as on the web site).</li>'
              '<li><strong>Practice answers</strong>: when you answer an old question again. They decide what goes to the review list: '
              'a question is "to review" when your last answer to it was wrong.</li>'
              '<li><strong>Study state</strong> per chapter: <code>NOT_STARTED</code> → <code>STUDYING</code> → <code>REVIEWING</code> → '
              '<code>DONE</code>, a confidence from 1 to 5, and short notes about your weak points. You can tell the agent: '
              '"Mark week 6 as done, my confidence is 4."</li>'
              '<li><strong>Study diary</strong>: a few sentences at the end of each session. The next session starts from it.</li>'
              '</ul>'),
        ]),
      HelpSection('rules', 'Rules', [
        if (!teacher)
          const Para('<ul>'
              '<li><strong>You choose.</strong> The agent shows the question; you choose the option. Letting the agent answer for you only hurts '
              'your exam result, and only your first answer counts.</li>'
              '<li><strong>You write your questions.</strong> The agent gives feedback; it does not write them. The automatic check and the '
              'instructor see copied or AI-written questions.</li>'
              '<li>The agent does not solve lab work or homework.</li>'
              '<li>The agent asks before it posts a comment, reports a problem or sends a question. Read the text first.</li>'
              '<li>AI can be wrong. When the agent and the chapter text do not agree, the chapter text wins. Report a wrong key with '
              '<code>flag_question</code>.</li>'
              '</ul>')
        else
          const Para('<ul>'
              '<li>Every change is made in your name. Read the agent\'s plan before you say yes.</li>'
              '<li>Notes for students (REVISE, REJECT) must be in short, simple English.</li>'
              '<li>Real names and e-mail addresses are only for you. Do not let the agent put them in comments.</li>'
              '<li>Exams are printed on the web site (Question pool → Exams → Form A / Key A).</li>'
              '</ul>'),
      ]),
      const HelpSection('trouble', 'Problems and answers', short: 'Problems', [
        Pairs('You see', 'What to do', [
          ('401, "Missing or wrong MCP token"', 'The token is wrong, old or deleted. Create a new token and put it in your app again.'),
          ('No sis tools in the app', 'Restart the app. Check the config file (a missing comma breaks JSON). In Claude Code, write <code>/mcp</code>.'),
          ('"Answer the question first"', 'Normal: the discussion opens after you answer.'),
          ('"already answered … use practice_answer"', 'Normal: the first answer does not change. Practise it instead.'),
          ('"You already have 2 questions in this chapter"', 'The limit per chapter. Rejected questions do not count.'),
          ('"This chapter is closed for new questions"', 'The instructor closed it. You can still study and answer.'),
          ('Claude Desktop: "spawn npx ENOENT"', 'Node.js is not installed, or the app was opened before you installed it. Install Node.js and restart.'),
        ]),
      ]),
      HelpSection('privacy', 'Privacy and safety', short: 'Privacy', [
        Para('<ul>'
            '<li>Keep the token secret. Do not put it in a public GitHub repository or a screenshot.</li>'
            '<li>The site stores only a fingerprint of the token, not the token itself. Nobody can show it to you again.</li>'
            '${teacher ? '' : '<li>The instructor can see your study state, notes and diary. Other students cannot; they see only your nickname next to your questions and comments.</li>'}'
            '<li>The AI app sends what it reads (chapter texts, questions) to its own company. Your real name is not sent: the agent knows you by '
            'your nickname${teacher ? ' (except on the instructor tools, which show real names to you)' : ''}.</li>'
            '<li>Delete the token on the <a href="/agent">AI agent</a> page when you stop using it.</li>'
            '</ul>'),
      ]),
    ];

const _firstStudentEn = <HelpBlock>[
  Para('<p>Think of the agent as a tutor who has read your course. You say what you want in your own words — in English or Turkish — and it '
      'chooses the right tools itself. It will not give you an answer before you choose one, it does not write your questions for you, and '
      'everything it learns about you (weak topics, notes, what you studied) is saved on the site, so you can continue in another app or on '
      'another day.</p>'
      '<p>What people use it for:</p>'
      '<ul>'
      '<li><strong>Understanding a topic</strong> — have a chapter or a single topic explained in small parts, with examples and check '
      'questions, in the language you prefer.</li>'
      '<li><strong>Exam practice</strong> — answer pool questions by topic or by week; the exams are built from the same pool.</li>'
      '<li><strong>Learning from an exam</strong> — go through a published exam: what you missed, why the key is right, which topics to read '
      'again, then practise exactly those topics.</li>'
      '<li><strong>Keeping track</strong> — your progress, weak topics, and exam totals next to the class in one overview; a study plan for the week.</li>'
      '<li><strong>Writing questions</strong> — feedback on your draft before you submit it.</li>'
      '</ul>'
      '<p>A short example:</p>'),
  Chat([
    ('You', 'Show my progress and tell me what to study next.'),
    ('Agent', '<em>(calls get_progress)</em> You answered 4 of 11 questions in week 6. One answer was wrong. Shall we start with week 6?'),
    ('You', 'Yes. Teach me the main ideas, then ask me 3 questions.'),
    ('Agent', '<em>(read_chapter)</em> … <em>(next_question)</em> Question 1: Which activity is static testing? A) … B) … C) … D) … Which one do you choose?'),
    ('You', 'B'),
    ('Agent', '<em>(answer_question with B)</em> Correct! A review checks a work product without running it …'),
    ('You', "That's enough for today."),
    ('Agent', '<em>(update_study_state, log_study_session)</em> I saved your notes. Next time we start with the question you got wrong.'),
  ]),
  Para('<p>Useful sentences:</p>'),
  Prompts([
    'Show my progress and tell me what to study next.',
    'Teach me week 7 in small parts. Ask me a check question after each part.',
    'Quiz me with 5 new pool questions from week 6.',
    "Let's review the questions I got wrong.",
    'I wrote a question for week 5. Give me feedback, but do not write it for me.',
    'Explain this answer again in Turkish.',
    'Go through my midterm: what did I miss and which topics should I read again?',
  ]),
  Para('<p>Ready prompts (if your app shows them): <code>study_plan</code>, <code>study_chapter</code>, <code>quiz_me</code>, '
      '<code>review_mistakes</code>, <code>review_exam</code>, <code>improve_my_question</code>.</p>'),
];

const _firstTeacherEn = <HelpBlock>[
  Para('<p>Think of the agent as an assistant who has read your course and can also edit it. You say what you want in your own words — '
      'Turkish or English — and it chooses the tools itself. It only reads until you ask for a change; before every change it shows what '
      'it is about to do and waits for your yes. It cannot delete people, exams or sessions; those stay on the web site.</p>'
      '<p>What it is good for:</p>'
      '<ul>'
      '<li><strong>Course content</strong> — add or rewrite a chapter section (that is how topics are made), link pool and exam questions to '
      'topics, see which topics the class finds hard.</li>'
      '<li><strong>Question review</strong> — go through the waiting questions with the AI check and statistics, find questions with a '
      'doubtful key or weak distractors, answer problem reports.</li>'
      '<li><strong>Exams</strong> — build an exam from the pool or write one from scratch, add or edit questions, options and rationales, '
      'write the explanations students see after publishing, tag questions with topics.</li>'
      '<li><strong>Results</strong> — enter or correct result sheets, publish, read the analysis per question, topic and student.</li>'
      '<li><strong>Attendance</strong> — open and close a session, add late students by hand, decide flagged records, get the attendance '
      'report of the course or of one student, export a session.</li>'
      '<li><strong>Following students</strong> — participation, study notes, weak topics, attendance and exam history of one student or of '
      'the whole class in one report.</li>'
      '</ul>'
      '<p>Examples:</p>'),
  Prompts([
    '7. haftanın bekleyen sorularını birlikte inceleyelim. Her biri için öneri ver, kararı ben vereyim.',
    'Write a weekly report: who is behind, which chapters need more approved questions?',
    'Which approved questions may have a wrong key or a weak distractor?',
    'Tag every question of Midterm 1 with a topic; show me the table before you save.',
    'Add a section on Karnaugh maps to chapter 6, in English and Turkish.',
    "Open today's attendance session for 15 minutes, then add these three late students.",
    "Ayşe Kaya'nın durumunu göster: soruları, cevapları, çalışma notları, yoklaması.",
    'Build an exam with 3 questions from each week, 2 forms.',
  ]),
  Para('<p>An exam the agent builds is printed on the Exams page.</p>', small: true),
  Para('<p>Ready prompts: <code>review_pending</code>, <code>weekly_report</code>, <code>tag_exam_topics</code>.</p>'),
  Note('The agent is told to show its plan and ask you before every change (approve, reject, edit, exam, results, attendance, import, '
      'chapters). Read the plan before you say yes; replacing a whole exam or removing an exam question also deletes the stored answers.'),
];

/* =====================================================================  TÜRKÇE  ===== */

List<HelpSection> _turkish(bool teacher) => [
      HelpSection('what', 'Nedir?', [
        Para('<p><strong>MCP</strong> (Model Context Protocol), bir yapay zekâ uygulamasının bu siteyle konuşmasını sağlar. Bağladıktan sonra '
            'hiçbir şeyi kopyalayıp yapıştırmazsınız; ajan ${teacher ? 'dersi sizin için okur — liste, bölüm metinleri ve konular, soru havuzu, sınavlar ve sonuçlar, yoklama — sorularınızı '
                'cevaplar ve siz söyleyince değiştirir: bölüm düzenler, soru onaylar, sınav hazırlar ya da düzenler, sonuç girer, yoklama oturumu açar.' : 'bölüm metinlerini ve konuları kendisi okur, havuzdan size soru sorar, cevabınızı kontrol eder, sınav sonucunuzu '
                'sizinle birlikte inceler ve neler çalıştığınızı hatırlar.'}</p>'),
        if (!teacher)
          const Para('<p>Havuz kullanan derslerin sınavları o havuzdaki onaylı sorulardan oluşur. Yani havuzu ajanla çalışmak gerçek sınav hazırlığıdır.</p>'),
      ]),
      const HelpSection('need', 'Neler gerekir?', [
        Para('<ul>'
            '<li>MCP destekleyen bir uygulama: <strong>Claude Code</strong>, <strong>Claude Desktop</strong>, <strong>VS Code</strong> '
            '(GitHub Copilot, agent modu), <strong>Cursor</strong>, <strong>Codex CLI</strong> ya da <strong>Gemini CLI</strong>. '
            'Ücretsiz planlar genellikle günlük sınırla çalışır.</li>'
            '<li><a href="/agent">AI agent</a> sayfasından alacağınız kişisel <strong>token</strong>. Parola gibidir: siteye "bu benim" der.</li>'
            '<li>Bir bilgisayar. MCP uygulamaları telefonda çalışmaz.</li>'
            '</ul>'),
        Note('claude.ai ve ChatGPT web siteleri bağlanamaz; başka bir giriş yöntemi (OAuth) isterler. Yukarıdaki uygulamalardan birini kullanın.', warning: true),
      ]),
      HelpSection('setup', 'Üç adımda kurulum', short: 'Kurulum', [
        Para('<ol>'
            '<li><a href="/agent">AI agent</a> sayfasını açın, <strong>Create my token</strong> düğmesine basın. Token\'ı hemen kopyalayın: '
            'yalnızca bir kez gösterilir.</li>'
            '<li>Aynı sayfada uygulamanızı seçin ve hazır metni kopyalayın; token\'ınız içine yerleştirilmiştir. Sayfanın söylediği yere '
            'yapıştırın (<a href="#clients">uygulamaya göre adımlar</a>).</li>'
            '<li>Uygulamayı yeniden başlatın ve aşağıdaki cümleyi yazın. Ajan takma adınızla ve derslerinizle'
            '${teacher ? ' (her derste rolünüzle)' : ''} cevap vermeli. Bu kadar.</li>'
            '</ol>'),
        const Code("sis'ten whoami çağır."),
        const Para('<p>Token\'ı kaybettiniz ya da biri gördü mü? <strong>Create a new token</strong> düğmesine basın. Eski token hemen çalışmaz '
            'olur. Sonra yeni token\'ı uygulamanıza yazın.</p>', small: true),
      ]),
      HelpSection('clients', 'Uygulamaya göre adımlar', [
        Steps('Claude Code', subtitle: 'terminal', [
          'AI agent sayfasındaki <code>claude mcp add …</code> komutunu kopyalayıp terminalde çalıştırın.',
          '<code>claude</code> başlatın, <code>/mcp</code> yazın: <em>sis</em> "connected" görünmeli.',
          'Hazır komutlar <code>/</code> menüsünde görünür, örneğin <code>${teacher ? '/sis:weekly_report' : '/sis:study_chapter'}</code> '
              '(adı sürüme göre biraz değişebilir; <code>/</code> yazıp sis\'ü arayın).',
        ]),
        const Steps('Claude Desktop', [
          'Önce <a href="https://nodejs.org">Node.js</a> (LTS) kurun.',
          'Claude Desktop → <em>Settings → Developer → Edit Config</em>; <code>claude_desktop_config.json</code> açılır.',
          'AI agent sayfasındaki metni yapıştırın. Dosyada zaten <code>"mcpServers"</code> varsa yalnızca <code>"sis"</code> kısmını onun içine ekleyin.',
          'Claude Desktop\'u tamamen kapatıp yeniden açın. Sohbet kutusundaki araç simgesinde <em>sis</em> görünür.',
        ]),
        const Steps('VS Code', subtitle: 'GitHub Copilot', [
          'Komut paleti → <em>MCP: Open User Configuration</em> (ya da bir klasörde <code>.vscode/mcp.json</code>).',
          'AI agent sayfasındaki metni yapıştırın, <code>sis</code> üstündeki <em>Start</em>\'a basın.',
          'Copilot Chat\'i açın, <strong>Agent</strong> modunu seçin ve araç listesine bakın.',
        ]),
        const Steps('Cursor', [
          '<code>~/.cursor/mcp.json</code> dosyasını açın (Settings → MCP → Add new server).',
          'Metni yapıştırıp kaydedin. <em>sis</em> yanında yeşil nokta görünmeli.',
        ]),
        const Steps('Codex CLI', [
          '<code>[mcp_servers.sis]</code> kısmını <code>~/.codex/config.toml</code> dosyasına ekleyin.',
          'Token\'ı kabuğa tanımlayın: <code>export SIS_TOKEN="qp_…"</code> (kalıcı olsun diye <code>~/.zshrc</code> ya da <code>~/.bashrc</code> dosyasına yazın).',
          '<code>codex</code> başlatıp <code>/mcp</code> yazın.',
        ]),
        const Steps('Gemini CLI', [
          'Metni <code>~/.gemini/settings.json</code> dosyasına (<code>"mcpServers"</code> içine) ekleyin.',
          '<code>gemini</code> başlatıp <code>/mcp</code> yazın.',
        ]),
      ]),
      HelpSection('first', 'İlk oturum', teacher ? _firstTeacherTr : _firstStudentTr),
      HelpSection('tools', 'Ajan neler yapabilir?', [
        const Note('Tek token tüm SIS dersleriniz için geçerlidir. <code>list_courses</code> derslerinizi gösterir; diğer araçlar '
            '<code>course</code> parametresi (ders kodu, örneğin <code>SENG 403</code>) alır. Ajana hangi dersi kastettiğinizi söyleyin ya da '
            'başta bir kez belirtin: "Bugün X dersine çalışıyoruz."'),
        _toolTable(
          teacher,
          teacher
              ? const ['Katılım', 'İnceleme', 'Bildirimler', 'Liste', 'Bölüm, konu', 'Sınav', 'Yoklama', 'Ortak']
              : const ['Dersler', 'Öğrenme', 'Sınav', 'Yeni soru cevaplama', 'Tekrar', 'İlerleme', 'Sorularınız', 'Tartışma'],
          firstAnswerNote: 'ilk cevap, sayılır',
          practiceNote: 'ilk cevabı değiştirmez',
        ),
        const Para('<p>Ajan kişi, liste kaydı, sınav ya da yoklama oturumu silemez. Bunlar için web sitesini kullanın. Değişiklik yapan araçlar önce size sorar.</p>',
            small: true),
      ]),
      if (!teacher)
        const HelpSection('progress', 'İlerlemeniz nasıl saklanır?', short: 'İlerlemeniz', [
          Para('<p>İlerlemeniz yapay zekâ uygulamasında değil, sitede saklanır. Yarın, başka bir bilgisayarda ya da başka bir uygulamayla '
              'kaldığınız yerden devam edersiniz.</p>'
              '<ul>'
              '<li><strong>İlk cevaplar</strong>: sayılan cevaplar (web sitesindekiyle aynı).</li>'
              '<li><strong>Tekrar cevapları</strong>: eski bir soruyu yeniden cevapladığınızda. Tekrar listesini bunlar belirler: bir soruya '
              'son cevabınız yanlışsa soru "tekrar edilecek" olur.</li>'
              '<li><strong>Bölüm başına çalışma durumu</strong>: <code>NOT_STARTED</code> (başlanmadı) → <code>STUDYING</code> (çalışılıyor) → '
              '<code>REVIEWING</code> (tekrar) → <code>DONE</code> (bitti), 1–5 arası güven puanı ve zayıf noktalarınızla ilgili kısa notlar. '
              'Ajana "6. haftayı bitti olarak işaretle, güvenim 4" diyebilirsiniz.</li>'
              '<li><strong>Çalışma günlüğü</strong>: her oturumun sonunda birkaç cümle. Sonraki oturum buradan başlar.</li>'
              '</ul>'),
        ]),
      HelpSection('rules', 'Kurallar', [
        if (!teacher)
          const Para('<ul>'
              '<li><strong>Seçimi siz yaparsınız.</strong> Ajan soruyu gösterir, şıkkı siz seçersiniz. Ajana cevaplatmak yalnızca sınav '
              'sonucunuza zarar verir; üstelik yalnız ilk cevap sayılır.</li>'
              '<li><strong>Sorularınızı siz yazarsınız.</strong> Ajan geri bildirim verir, yazmaz. Otomatik kontrol ve eğitmen kopya ya da '
              'yapay zekâya yazdırılmış soruları fark eder.</li>'
              '<li>Ajan lab ödevini ya da ev ödevini çözmez.</li>'
              '<li>Ajan yorum göndermeden, sorun bildirmeden ya da soru göndermeden önce size sorar. Önce metni okuyun.</li>'
              '<li>Yapay zekâ yanılabilir. Ajan ile bölüm metni çelişirse bölüm metni geçerlidir. Yanlış anahtarı <code>flag_question</code> ile bildirin.</li>'
              '</ul>')
        else
          const Para('<ul>'
              '<li>Her değişiklik sizin adınıza yapılır. "Evet" demeden önce ajanın planını okuyun.</li>'
              '<li>Öğrenciye giden notlar (REVISE, REJECT) kısa ve sade İngilizce olmalı.</li>'
              '<li>Gerçek adlar ve e-postalar yalnızca sizin için. Ajanın bunları yorumlara yazmasına izin vermeyin.</li>'
              '<li>Sınav çıktısı web sitesinden alınır (Soru havuzu → Exams → Form A / Key A).</li>'
              '</ul>'),
      ]),
      const HelpSection('trouble', 'Sorunlar ve çözümler', short: 'Sorunlar', [
        Pairs('Gördüğünüz', 'Ne yapmalı?', [
          ('401, "Missing or wrong MCP token"', 'Token yanlış, eski ya da silinmiş. Yeni token oluşturup uygulamaya yeniden yazın.'),
          ('Uygulamada sis araçları yok', 'Uygulamayı yeniden başlatın. Ayar dosyasını kontrol edin (eksik virgül JSON\'u bozar). Claude Code\'da <code>/mcp</code> yazın.'),
          ('"Answer the question first"', 'Normal: tartışma, cevap verdikten sonra açılır.'),
          ('"already answered … use practice_answer"', 'Normal: ilk cevap değişmez. Tekrar olarak çözün.'),
          ('"You already have 2 questions in this chapter"', 'Bölüm başına sınır. Reddedilen sorular sayılmaz.'),
          ('"This chapter is closed for new questions"', 'Eğitmen bölümü kapattı. Çalışmaya ve cevaplamaya devam edebilirsiniz.'),
          ('Claude Desktop: "spawn npx ENOENT"', 'Node.js kurulu değil ya da uygulama kurulumdan önce açılmış. Node.js kurun, uygulamayı yeniden başlatın.'),
        ]),
      ]),
      HelpSection('privacy', 'Gizlilik ve güvenlik', short: 'Gizlilik', [
        Para('<ul>'
            '<li>Token\'ı gizli tutun. Herkese açık bir GitHub deposuna ya da ekran görüntüsüne koymayın.</li>'
            '<li>Site token\'ın kendisini değil, yalnızca parmak izini saklar. Kimse onu size yeniden gösteremez.</li>'
            '${teacher ? '' : '<li>Eğitmen çalışma durumunuzu, notlarınızı ve günlüğünüzü görebilir. Diğer öğrenciler göremez; sorularınızın ve yorumlarınızın yanında yalnızca takma adınızı görürler.</li>'}'
            '<li>Yapay zekâ uygulaması okuduklarını (bölüm metinleri, sorular) kendi şirketine gönderir. Gerçek adınız gönderilmez; ajan sizi '
            'takma adınızla tanır${teacher ? ' (gerçek adları size gösteren eğitmen araçları hariç)' : ''}.</li>'
            '<li>Kullanmayı bıraktığınızda token\'ı <a href="/agent">AI agent</a> sayfasından silin.</li>'
            '</ul>'),
      ]),
    ];

const _firstStudentTr = <HelpBlock>[
  Para('<p>Ajanı dersinizi okumuş bir çalışma arkadaşı gibi düşünün. Ne istediğinizi kendi cümlelerinizle — Türkçe ya da İngilizce — '
      'söylersiniz, doğru aracı kendisi seçer. Siz şık seçmeden cevabı söylemez, sorularınızı sizin yerinize yazmaz; sizinle ilgili öğrendiği '
      'her şey (zayıf konular, notlar, ne çalıştığınız) sitede saklanır, başka bir uygulamada ya da başka bir gün kaldığınız yerden devam '
      'edersiniz.</p>'
      '<p>Ne işe yarar:</p>'
      '<ul>'
      '<li><strong>Bir konuyu anlamak</strong> — bir bölümü ya da tek bir konuyu küçük parçalarla, örneklerle ve kontrol sorularıyla, '
      'istediğiniz dilde anlattırmak.</li>'
      '<li><strong>Sınava hazırlanmak</strong> — havuz sorularını konuya ya da haftaya göre çözmek; sınavlar aynı havuzdan hazırlanıyor.</li>'
      '<li><strong>Sınavdan öğrenmek</strong> — yayınlanmış bir sınavı baştan sona geçmek: neyi kaçırdınız, doğru cevap neden doğru, hangi '
      'konuları yeniden okumalısınız; sonra tam o konulardan pratik.</li>'
      '<li><strong>Takip</strong> — ilerlemeniz, zayıf konularınız, ve sınıfın yanında sınav puanlarınız tek bakışta; haftalık çalışma planı.</li>'
      '<li><strong>Soru yazmak</strong> — göndermeden önce taslağınıza geri bildirim.</li>'
      '</ul>'
      '<p>Kısa bir örnek:</p>'),
  Chat([
    ('Siz', 'İlerlememi göster, sırada ne var?'),
    ('Ajan', '<em>(get_progress)</em> 6. haftada 11 sorudan 4\'ünü cevapladın, biri yanlış. 6. haftayla başlayalım mı?'),
    ('Siz', 'Evet. Önce ana fikirleri anlat, sonra 3 soru sor.'),
    ('Ajan', '<em>(read_chapter)</em> … <em>(next_question)</em> Soru 1: Which activity is static testing? A) … B) … C) … D) … Hangisini seçiyorsun?'),
    ('Siz', 'B'),
    ('Ajan', '<em>(answer_question, B)</em> Doğru! Gözden geçirme, ürünü çalıştırmadan inceler …'),
    ('Siz', 'Bugünlük bu kadar.'),
    ('Ajan', '<em>(update_study_state, log_study_session)</em> Notlarını kaydettim. Gelecek sefer yanlış yaptığın soruyla başlayacağız.'),
  ]),
  Para('<p>İşe yarayan cümleler:</p>'),
  Prompts([
    'İlerlememi göster, sırada ne var?',
    '7. haftayı küçük parçalarla anlat; her parçadan sonra bir kontrol sorusu sor.',
    '6. haftadan 5 yeni havuz sorusu sor.',
    'Yanlış yaptığım soruları tekrar edelim.',
    '5. hafta için bir soru yazdım; geri bildirim ver ama benim yerime yazma.',
    'Bu cevabı Türkçe olarak yeniden açıkla.',
    'Vize sınavımı birlikte geçelim: neleri kaçırdım, hangi konuları yeniden okumalıyım?',
  ]),
  Para('<p>Hazır komutlar (uygulamanız gösteriyorsa): <code>study_plan</code>, <code>study_chapter</code>, <code>quiz_me</code>, '
      '<code>review_mistakes</code>, <code>review_exam</code>, <code>improve_my_question</code>.</p>'),
];

const _firstTeacherTr = <HelpBlock>[
  Para('<p>Ajanı dersinizi okumuş ve düzenleyebilen bir asistan gibi düşünün. Ne istediğinizi kendi cümlelerinizle — Türkçe ya da İngilizce — '
      'söylersiniz, araçları kendisi seçer. Siz değişiklik istemedikçe yalnızca okur; her değişiklikten önce ne yapacağını gösterir ve '
      'onayınızı bekler. Kişi, sınav ya da oturum silemez; bunlar web sitesinde kalır.</p>'
      '<p>Ne işe yarar:</p>'
      '<ul>'
      '<li><strong>Ders içeriği</strong> — bölüm metnine yeni bir kısım eklemek ya da yazdırmak (konular böyle oluşur), havuz ve sınav '
      'sorularını konulara bağlamak, sınıfın hangi konularda zorlandığını görmek.</li>'
      '<li><strong>Soru inceleme</strong> — bekleyen soruları yapay zekâ kontrolü ve istatistiklerle gözden geçirmek, anahtarı şüpheli ya da '
      'çeldiricisi zayıf soruları bulmak, bildirimleri yanıtlamak.</li>'
      '<li><strong>Sınav</strong> — havuzdan sınav hazırlamak ya da sıfırdan yazmak, soru/şık/gerekçe eklemek ve düzenlemek, yayından sonra '
      'öğrencinin göreceği açıklamaları yazmak, soruları konularla etiketlemek.</li>'
      '<li><strong>Sonuçlar</strong> — sonuç kâğıtlarını girmek ya da düzeltmek, yayınlamak, soru/konu/öğrenci bazında analizi okumak.</li>'
      '<li><strong>Yoklama</strong> — oturum açıp kapatmak, geç gelenleri elle eklemek, işaretli kayıtlara karar vermek, dersin ya da bir '
      'öğrencinin yoklama raporunu almak, oturumu dışa aktarmak.</li>'
      '<li><strong>Öğrenci takibi</strong> — bir öğrencinin ya da tüm sınıfın katılımı, çalışma notları, zayıf konuları, yoklaması ve sınav '
      'geçmişi tek raporda.</li>'
      '</ul>'
      '<p>Örnekler:</p>'),
  Prompts([
    '7. haftanın bekleyen sorularını birlikte inceleyelim. Her biri için öneri ver, kararı ben vereyim.',
    'Haftalık rapor yaz: kim geride, hangi bölümlerde onaylı soru az?',
    'Hangi onaylı soruların anahtarı yanlış ya da çeldiricisi zayıf olabilir?',
    "Vize 1'in her sorusunu bir konuyla etiketle; kaydetmeden önce tabloyu göster.",
    '6. bölüme Karnaugh haritaları diye bir kısım ekle, İngilizce ve Türkçe.',
    'Bugünün yoklama oturumunu 15 dakikalığına aç, sonra şu üç geç gelen öğrenciyi ekle.',
    "Ayşe Kaya'nın durumunu göster: soruları, cevapları, çalışma notları, yoklaması.",
    'Her haftadan 3 soruyla 2 formlu bir sınav hazırla.',
  ]),
  Para('<p>Ajanın hazırladığı sınavın çıktısını Exams sayfasından alın.</p>', small: true),
  Para('<p>Hazır komutlar: <code>review_pending</code>, <code>weekly_report</code>, <code>tag_exam_topics</code>.</p>'),
  Note('Ajana her değişiklikten önce (onay, ret, düzenleme, sınav, sonuç, yoklama, liste aktarma, bölüm) planını gösterip size sorması '
      'söylenmiştir. "Evet" demeden önce planı okuyun; bir sınavı bütünüyle değiştirmek ya da bir sınav sorusunu silmek kayıtlı cevapları da siler.'),
];
