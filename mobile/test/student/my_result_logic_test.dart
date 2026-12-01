import 'package:flutter_test/flutter_test.dart';
import 'package:sis_mobile/features/student/my_result_logic.dart';
import 'package:sis_mobile/ui/html.dart';

// Port of frontend/src/app/student/my-result.logic.spec.ts.
void main() {
  const topic = {'id': 1, 'chapterId': 2, 'chapterNumber': 5, 'chapterTitle': 'W5', 'number': 4, 'titleEn': 'A', 'titleTr': 'B'};

  test('counts graded questions below full points as missed, ungraded not', () {
    expect(isMissed(0, 4), isTrue);
    expect(isMissed(4, 4), isFalse);
    expect(isMissed(5, 10), isTrue);
    expect(isMissed(null, 10), isFalse);
  });

  test('keeps review topics in server order and sorts questions by position', () {
    final d = <String, dynamic>{
      'examId': 1, 'title': 'Vize', 'examDate': null, 'points': 4, 'maxPoints': 8,
      'questions': [
        {'position': 2, 'text': 'b', 'type': 'CHOICE', 'myAnswer': 'A', 'correctChoice': 'B', 'correct': false, 'points': 0, 'maxPoints': 4, 'topics': [topic]},
        {'position': 1, 'text': 'a', 'type': 'CHOICE', 'myAnswer': 'C', 'correctChoice': 'C', 'correct': true, 'points': 4, 'maxPoints': 4},
      ],
      'reviewTopics': [
        {'topic': {...topic, 'id': 7}, 'missed': 0, 'total': 1},
        {'topic': topic, 'missed': 1, 'total': 1},
      ],
    };
    final v = resultView(d);
    expect(v.questions.map((q) => q.position), [1, 2]);
    expect(v.reviewTopics.map((r) => r.topic.id), [7, 1]);
    expect(v.missedCount, 1);
    expect(v.hasTopics, isTrue);
    expect(v.questions[1].topicList[0].titleEn, 'A');
    expect(v.questions.map((q) => q.status), [QuestionStatus.right, QuestionStatus.wrong]);
    expect(v.hasQuestionStats, isFalse);
  });

  test('splits fenced code blocks out of the question text', () {
    expect(PlainQuestionText.segments('What prints?\n```java\nint x = 1;\n  x++;\n```\nPick one.'), [
      (false, 'What prints?'),
      (true, 'int x = 1;\n  x++;'),
      (false, 'Pick one.'),
    ]);
    expect(PlainQuestionText.segments('plain <b>text</b>'), [(false, 'plain <b>text</b>')]);
    expect(PlainQuestionText.segments(null), isEmpty);
  });

  const base = <String, dynamic>{'position': 1, 'text': 'q', 'type': 'CHOICE', 'myAnswer': 'B', 'correctChoice': 'C', 'correct': false, 'points': 0, 'maxPoints': 4};

  test('shows each letter once with text, class share, key and my choice', () {
    final rows = optionRows({
      ...base,
      'options': [
        {'letter': 'A', 'text': 'one', 'rationale': null},
        {'letter': 'B', 'text': 'two', 'rationale': 'no'},
        {'letter': 'C', 'text': 'three', 'rationale': 'yes'},
      ],
      'stats': {'answered': 10, 'correctShare': 0.6, 'averagePoints': 2.4, 'choiceCounts': {'A': 1, 'B': 2, 'C': 6, 'D': 0, 'blank': 1}},
    });
    expect(rows.map((r) => r.letter), ['A', 'B', 'C', 'D']);
    final b = rows[1];
    expect([b.letter, b.text, b.rationale, b.correct, b.mine, b.count, b.share], ['B', 'two', 'no', false, true, 2, 0.2]);
    expect(rows[2].correct, isTrue);
    expect(rows[3].text, isNull);
    final s = questionStats({
      ...base,
      'stats': {'answered': 10, 'correctShare': 0.6, 'averagePoints': null, 'choiceCounts': {'A': 9, 'blank': 1}},
    })!;
    expect(s.blank, 1);
    expect(s.blankShare, 0.1);
  });

  test('falls back to the letter-only line without option texts and counts; no stats → nothing', () {
    expect(optionRows(base), isEmpty);
    expect(
        optionRows({
          ...base,
          'stats': {'answered': 3, 'correctShare': null, 'averagePoints': 4, 'choiceCounts': <String, dynamic>{}},
        }),
        isEmpty);
    expect(questionStats(base), isNull);
    final rows = optionRows({
      ...base,
      'options': [
        {'letter': 'A', 'text': 'only A', 'rationale': null},
      ],
    });
    expect(rows.map((r) => (r.letter, r.count)), [('A', null), ('B', null), ('C', null)]);
  });

  test('orders options by the stored labels and accepts lower-case answers', () {
    final rows = optionRows({
      ...base,
      'choiceLabels': 'DY',
      'myAnswer': ' y ',
      'correctChoice': 'D',
      'options': [
        {'letter': 'Y', 'text': 'false', 'rationale': '  '},
        {'letter': 'D', 'text': 'true', 'rationale': null},
      ],
    });
    expect(rows.map((r) => r.letter), ['D', 'Y']);
    expect(rows[1].mine, isTrue);
    expect(rows[1].rationale, isNull);
    expect(rows[0].correct, isTrue);
  });

  test('status: key decides, else the points', () {
    expect(questionStatus(correct: true, points: 0, maxPoints: 4), QuestionStatus.right);
    expect(questionStatus(correct: false, points: 4, maxPoints: 4), QuestionStatus.wrong);
    expect(questionStatus(points: null, maxPoints: 4), QuestionStatus.none);
    expect(questionStatus(points: 4, maxPoints: 4), QuestionStatus.right);
    expect(questionStatus(points: 1.5, maxPoints: 4), QuestionStatus.partial);
    expect(questionStatus(points: 0, maxPoints: 4), QuestionStatus.wrong);
  });

  test('shows a group stem only before the first question of the group', () {
    final v = resultView({
      'groups': [
        {'id': 9, 'position': 2, 'label': '2', 'text': 'stem', 'html': null},
      ],
      'questions': [
        {'position': 3, 'label': '2b', 'type': 'OPEN', 'points': null, 'maxPoints': 5, 'groupId': 9},
        {'position': 1, 'label': '1', 'type': 'OPEN', 'points': 5, 'maxPoints': 5},
        {'position': 2, 'label': '2a', 'type': 'OPEN', 'points': 2, 'maxPoints': 5, 'groupId': 9},
      ],
    });
    expect(v.questions.map((q) => q.printed), ['1', '2a', '2b']);
    expect(v.questions.map((q) => q.groupHead?['id']), [null, 9, null]);
    expect(v.questions.map((q) => q.status), [QuestionStatus.right, QuestionStatus.partial, QuestionStatus.none]);
    expect(v.missedCount, 1);
    expect(v.hasTopics, isFalse);
  });

  test('orders by the lowest class correct share, unknown last', () {
    final list = <(int, double?)>[(1, 0.9), (2, null), (3, 0.2), (4, 0.2)];
    expect(sortByMostMissed(list, position: (q) => q.$1, correctShare: (q) => q.$2).map((x) => x.$1), [3, 4, 1, 2]);
  });

  test('writes the class share in Turkish with the right suffix', () {
    expect(correctShareText(0.72), "Sınıfın %72'si doğru yanıtladı");
    expect([0, 3, 6, 10, 40, 60, 90, 100].map(possessiveSuffix), ['ı', 'ü', 'sı', 'u', 'ı', 'ı', 'ı', 'ü']);
    expect(correctShareText(null), isNull);
    expect(percent(0.005), 1);
    expect(percent(double.nan), isNull);
  });
}
