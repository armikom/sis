import 'package:flutter_test/flutter_test.dart';
import 'package:sis_mobile/features/teacher/manual_pick_logic.dart';

final roster = [
  {'studentNo': '210201001', 'fullName': 'Ayşe IŞIK'},
  {'studentNo': '210201002', 'fullName': 'Mehmet Öztürk'},
  {'studentNo': '220201010', 'fullName': 'Ali Işık Demir'},
  {'studentNo': '230201002', 'fullName': 'Zeynep Kaya'},
];

void main() {
  test('name search folds Turkish and needs every word', () {
    expect(rosterMatches(roster, 'isik', {}).map((p) => p.studentNo), ['210201001', '220201010']);
    expect(rosterMatches(roster, 'ali ışık', {}).map((p) => p.studentNo), ['220201010']);
    expect(rosterMatches(roster, 'OZTURK', {}).map((p) => p.fullName), ['Mehmet Öztürk']);
  });

  test('number substring; absent first', () {
    expect(rosterMatches(roster, '0201002', {}).map((p) => p.studentNo), ['210201002', '230201002']);
    final picks = rosterMatches(roster, 'isik', {'210201001'});
    expect(picks.map((p) => [p.studentNo, p.present]), [['220201010', false], ['210201001', true]]);
    expect(rosterMatches(roster, ' ', {}), isEmpty);
  });

  test('resolve', () {
    expect(resolveManualNo(roster, '210201002', {}), '210201002');
    expect(resolveManualNo(roster, 'zeynep', {}), '230201002');
    expect(resolveManualNo(roster, '999999999', {}), '999999999');
    expect(resolveManualNo(roster, 'isik', {}), isNull);
    expect(resolveManualNo(roster, 'nobody', {}), isNull);
    expect(resolveManualNo(roster, '0201', {}), isNull);
  });
}
