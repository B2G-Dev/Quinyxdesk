import 'package:flutter_hbb/common/peer_groups.dart';
import 'package:flutter_test/flutter_test.dart';

List<PeerGroup<String>> _group(List<String> names) =>
    groupByName(names, (name) => name);

void main() {
  test('peers named "<group> - <name>" share a group, ignoring case', () {
    final groups = _group([
      'S Maria - Recepção',
      'Centro - Diretoria',
      's maria - Lousa 2',
      'S Maria - Sala 3',
    ]);

    expect(groups.map((g) => g.name), ['Centro', 'S Maria']);
    expect(groups[1].items,
        ['S Maria - Recepção', 's maria - Lousa 2', 'S Maria - Sala 3']);
  });

  test('peers without the separator come last, in no group', () {
    final groups = _group([
      'DESKTOP-4F2K',
      'S Maria - Recepção',
      'S Maria-Sala 3',
      ' - sem prefixo',
    ]);

    expect(groups.map((g) => g.name), ['S Maria', null]);
    expect(groups.last.items,
        ['DESKTOP-4F2K', 'S Maria-Sala 3', ' - sem prefixo']);
  });

  test('groups sort ignoring accents', () {
    final groups = _group(['Centro - A', 'Água Boa - B', 'Bairro - C']);

    expect(groups.map((g) => g.name), ['Água Boa', 'Bairro', 'Centro']);
  });

  test('a list with no group names stays a single group', () {
    final groups = _group(['DESKTOP-4F2K', 'Notebook']);

    expect(groups, hasLength(1));
    expect(groups.single.name, isNull);
  });
}
