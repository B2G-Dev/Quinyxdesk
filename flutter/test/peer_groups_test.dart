import 'dart:convert';

import 'package:flutter_hbb/common/peer_groups.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('groupPeers', () {
    test('peers share a group whatever its spelling, in their own order', () {
      final groupOf = {
        '1': 'S Maria',
        '2': 'Centro',
        '3': ' s  maria ',
        '5': 'Água Boa',
      };
      final groups = groupPeers(['1', '2', '3', '4', '5'], (id) => groupOf[id]);

      expect(
          groups.map((g) => g.name), ['Água Boa', 'Centro', 'S Maria', null]);
      expect(groups[2].items, ['1', '3']);
      expect(groups.last.items, ['4']);
    });

    test('a list with no groups stays a single unnamed group', () {
      final groups = groupPeers(['1', '2'], (_) => '');

      expect(groups.single.name, isNull);
    });
  });

  test('group names are distinct across spellings and sorted', () {
    expect(
      peerGroupNames({'1': 'S Maria', '2': 's maria', '3': 'Centro'}),
      ['Centro', 'S Maria'],
    );
  });

  test('a malformed stored option reads as no groups', () {
    expect(decodePeerGroups(''), isEmpty);
    expect(decodePeerGroups('[1, 2]'), isEmpty);
    expect(decodePeerGroups('{"1": "S Maria", "2": 3, "3": ""}'),
        {'1': 'S Maria'});
  });

  group('devices file', () {
    test('round-trips ids, aliases and groups', () {
      final file = encodeDevices(const [
        Device(id: '123456789', alias: 'Recepção', group: 'S Maria'),
        Device(id: '987654321'),
      ]);
      final read = decodeDevices(file);

      expect(read.skipped, 0);
      expect(read.groupCount, 1);
      expect(read.devices.map((d) => d.toJson()), [
        {'id': '123456789', 'alias': 'Recepção', 'group': 'S Maria'},
        {'id': '987654321'},
      ]);
    });

    test('rejects a file that is not one', () {
      expect(() => decodeDevices('not json'), throwsFormatException);
      expect(() => decodeDevices('{"devices": []}'), throwsFormatException);
      expect(
          () => decodeDevices(jsonEncode({
                'format': kDevicesFileFormat,
                'version': kDevicesFileVersion + 1,
                'devices': [],
              })),
          throwsFormatException);
    });

    test('skips entries that cannot be trusted and keeps the last repeat', () {
      final read = decodeDevices(jsonEncode({
        'format': kDevicesFileFormat,
        'version': kDevicesFileVersion,
        'devices': [
          {'id': '../../config'},
          {'id': 'C:\\peers'},
          {'id': 'base64_MTIzNDU2Nzg5'},
          {'id': 'COM1'},
          {'id': 'nul.txt'},
          {'id': '222222222', 'group': 7},
          'not an object',
          {'id': '333333333', 'group': 'Antigo'},
          {'id': '333333333', 'group': 'S Maria'},
          {'id': '192.168.0.10:21118'},
          {'id': '[fe80::1]:21118'},
        ],
      }));

      expect(read.skipped, 7);
      expect(read.devices.map((d) => d.id),
          ['333333333', '192.168.0.10:21118', '[fe80::1]:21118']);
      expect(read.devices.first.group, 'S Maria');
    });

    test('cuts a long name instead of losing the device', () {
      final read = decodeDevices(encodeDevices(
          [Device(id: '111111111', alias: 'x' * (kMaxPeerTextLength + 20))]));

      expect(read.skipped, 0);
      expect(read.devices.single.alias, hasLength(kMaxPeerTextLength));
    });
  });
}
