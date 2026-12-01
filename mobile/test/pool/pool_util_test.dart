import 'package:flutter_test/flutter_test.dart';
import 'package:sis_mobile/core/api.dart' show Json;
import 'package:sis_mobile/features/pool/pool_util.dart';
import 'package:sis_mobile/ui/html.dart' show slug;
import 'package:sis_mobile/ui/topics.dart';

// Port of frontend/src/app/pool/pool-util.spec.ts, plus the section lookup of shared/topics/topic.spec.ts.

Json c(int id, int? parentId) => {'id': id, 'parent_id': parentId, 'author': 'a', 'is_ai': false, 'wrote_question': false, 'mine': false, 'body': '', 'created_at': ''};
Json q(int id, [Json extra = const {}]) =>
    {'id': id, 'stem': '', 'status': 'APPROVED', 'author': 'x', 'mine': false, 'attempted': false, 'my_correct': null, 'comments': 0, ...extra};

void main() {
  test('builds a two-level thread; replies to replies go under the first comment', () {
    final t = threadTree([c(1, null), c(2, 1), c(3, 2), c(4, null), c(5, 99)]);
    expect([for (final x in t) x.root['id']], [1, 4, 5]);
    expect([for (final x in t[0].replies) x['id']], [2, 3]);
    expect(t[1].replies, isEmpty);
  });

  test('a reply cycle does not hang the thread', () {
    final t = threadTree([c(1, 2), c(2, 1), c(3, null)]);
    expect([for (final x in t) x.root['id']], [3]);
  });

  test('finds the next unanswered approved question after the current one, wrapping around', () {
    final list = [q(1), q(2, {'attempted': true}), q(3, {'mine': true}), q(4, {'status': 'PENDING'}), q(5)];
    expect(nextTodo(list, 2), 5);
    expect(nextTodo(list, 5), 1);
    expect(nextTodo([q(7)], 7), isNull);
  });

  test('parses the AI review JSON and tolerates garbage', () {
    expect(parseAiReview('{"verdict":"OK"}')?['verdict'], 'OK');
    expect(parseAiReview('nope'), isNull);
    expect(parseAiReview('[1]'), isNull);
    expect(parseAiReview(null), isNull);
    expect(stringList(parseAiReview('{"issues":["a","b"],"duplicate_of":[3]}')?['issues']), ['a', 'b']);
    expect(stringList(null), isEmpty);
  });

  test('sums exam counts', () {
    expect(examTotal({1: 2, 2: '3', 3: null}), 5);
    expect(examTotal({}), 0);
  });

  test('reads options and reasons by letter', () {
    final question = {'option_a': 'a1', 'option_d': 'd1', 'rationale_b': 'rb'};
    expect(optionOf(question, 'A'), 'a1');
    expect(optionOf(question, 'D'), 'd1');
    expect(rationaleOf(question, 'B'), 'rb');
    expect(rationaleOf(question, 'C'), '');
  });

  group('chapter text sections', () {
    test('heading ids follow the GitHub rule of the web client', () {
      expect(slug('2.1 Static Testing!'), '21-static-testing');
      final s = splitDocSections('# Hello World\n\ntext');
      expect(s.single.id, 'hello-world');
      expect(s.single.level, 1);
    });

    test('cuts at h1–h4, keeps the text before the first heading and ignores headings in code blocks', () {
      final s = splitDocSections('intro\n\n# Week 5\n\n## 1. **First** topic\n\na\n\n```\n## not a heading\n```\n\n### Detail\n\nb\n\n##### too deep\n\n## 2. Second\n');
      expect([for (final x in s) x.id], ['', 'week-5', '1-first-topic', 'detail', '2-second']);
      expect([for (final x in s) x.level], [0, 1, 2, 3, 2]);
      expect(s[2].title, '1. First topic');
      expect(s[2].markdown, contains('## not a heading'));
      expect(s[3].markdown, contains('##### too deep'));
      expect(splitDocSections(''), isEmpty);
      expect(splitDocSections(null), isEmpty);
    });

    test('finds a section by its fragment, falling back to the section number', () {
      const t = Topic(id: 9, chapterId: 3, chapterNumber: 5, chapterTitle: 'Week 5', number: 4, titleEn: 'Infeasible test requirements', titleTr: 'Olanaksız test gereksinimleri');
      final s = splitDocSections('# Week 5\n\n## 4. Olanaksız test gereksinimleri\n\ntext');
      expect(s[findSection(s, t.fragment('tr'))].title, '4. Olanaksız test gereksinimleri');
      expect(findSection(s, t.fragment('en'), exactOnly: true), -1);
      // Same section number, other title (or the other language) → the section is still found.
      expect(s[findSection(s, t.fragment('en'))].level, 2);
      expect(findSection(s, 'unknown-section'), -1);
      expect(findSection(s, ''), -1);
    });
  });
}
