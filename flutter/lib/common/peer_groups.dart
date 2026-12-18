import 'dart:convert';

/// Longest group name, alias or peer id taken from an import file.
const kMaxPeerTextLength = 100;
const kMaxImportedDevices = 5000;
const kDevicesFileFormat = 'quinyxdesk-devices';
const kDevicesFileVersion = 1;

/// Collapses whitespace, so a pasted or imported name stays on one line.
String normalizePeerText(String text) =>
    text.replaceAll(RegExp(r'\s+'), ' ').trim();

/// The same for every spelling of a group name: "S Maria" and "s maria" are one group.
String peerGroupKey(String name) => normalizePeerText(name).toLowerCase();

/// Peer ids as the client takes them: a RustDesk id, an IP or host with a port, a bracketed
/// IPv6. Never a path, nor a name the peer file would get wrong: a "base64_" prefix is how
/// `PeerConfig::path` stores other ids, and Windows reserves device names even with ".toml".
bool isValidPeerId(String id) =>
    RegExp(r'^[A-Za-z0-9\[][A-Za-z0-9_.:@\-\[\]]{0,99}$').hasMatch(id) &&
    !id.toLowerCase().startsWith('base64_') &&
    !RegExp(r'^(con|prn|aux|nul|com[0-9]|lpt[0-9])(\..*)?$',
            caseSensitive: false)
        .hasMatch(id);

String _limited(String text) => text.length > kMaxPeerTextLength
    ? text.substring(0, kMaxPeerTextLength).trim()
    : text;

class PeerGroup<T> {
  /// The first spelling met, or null for the items in no group.
  final String? name;
  final List<T> items;

  PeerGroup(this.name, this.items);

  String get key => name == null ? '' : peerGroupKey(name!);
}

// Lowercase, with the accents of Portuguese names folded, so "Água Boa" sorts among the A's.
String _sortKey(String name) {
  const accented = 'áàâãäéèêëíìîïóòôõöúùûüç';
  const plain = 'aaaaaeeeeiiiiooooouuuuc';
  return name.toLowerCase().split('').map((c) {
    final i = accented.indexOf(c);
    return i < 0 ? c : plain[i];
  }).join();
}

int comparePeerGroupNames(String a, String b) =>
    _sortKey(a).compareTo(_sortKey(b));

/// Splits [items] by [groupOf] (null or blank: no group), keeping their order inside each group.
/// Named groups come first, sorted ignoring case and accents; the items in no group come last.
List<PeerGroup<T>> groupPeers<T>(List<T> items, String? Function(T) groupOf) {
  final groups = <String, PeerGroup<T>>{};
  final ungrouped = <T>[];
  for (final item in items) {
    final name = normalizePeerText(groupOf(item) ?? '');
    if (name.isEmpty) {
      ungrouped.add(item);
    } else {
      groups
          .putIfAbsent(peerGroupKey(name), () => PeerGroup(name, []))
          .items
          .add(item);
    }
  }
  final result = groups.values.toList()
    ..sort((a, b) => comparePeerGroupNames(a.name!, b.name!));
  if (ungrouped.isNotEmpty) result.add(PeerGroup(null, ungrouped));
  return result;
}

/// The distinct group names of [groups] (peer id to group), sorted as on screen.
List<String> peerGroupNames(Map<String, String> groups) {
  final names = <String, String>{};
  for (final name in groups.values) {
    names.putIfAbsent(peerGroupKey(name), () => name);
  }
  return names.values.toList()..sort(comparePeerGroupNames);
}

/// Peer id to group name, as stored. Anything malformed reads as no groups.
Map<String, String> decodePeerGroups(String stored) {
  try {
    final json = jsonDecode(stored);
    if (json is! Map) return {};
    return {
      for (final e in json.entries)
        if (e.key is String && e.value is String && e.value.isNotEmpty)
          e.key as String: e.value as String
    };
  } catch (_) {
    return {};
  }
}

class Device {
  final String id;
  final String alias;
  final String group;

  const Device({required this.id, this.alias = '', this.group = ''});

  Map<String, String> toJson() => {
        'id': id,
        if (alias.isNotEmpty) 'alias': alias,
        if (group.isNotEmpty) 'group': group,
      };
}

/// The export file: ids, aliases and groups only, never passwords.
String encodeDevices(List<Device> devices) =>
    const JsonEncoder.withIndent('  ').convert({
      'format': kDevicesFileFormat,
      'version': kDevicesFileVersion,
      'devices': devices.map((d) => d.toJson()).toList(),
    });

class DeviceImport {
  final List<Device> devices;

  /// Entries left out: not an object, or an id that cannot be taken.
  final int skipped;

  const DeviceImport(this.devices, this.skipped);

  int get groupCount => devices
      .map((d) => peerGroupKey(d.group))
      .where((k) => k.isNotEmpty)
      .toSet()
      .length;
}

/// Reads an export file. Throws a [FormatException] with a message for the user when it is not
/// one; skips the entries that cannot be trusted, keeping the last one of a repeated id.
DeviceImport decodeDevices(String text) {
  final Object? json;
  try {
    json = jsonDecode(text);
  } on FormatException {
    throw const FormatException('O arquivo não é um JSON válido.');
  }
  if (json is! Map || json['format'] != kDevicesFileFormat) {
    throw const FormatException(
        'O arquivo não é uma lista de equipamentos do QuinyxDesk.');
  }
  if (json['version'] != kDevicesFileVersion) {
    throw const FormatException(
        'O arquivo é de uma versão do QuinyxDesk que esta não entende.');
  }
  final entries = json['devices'];
  if (entries is! List) {
    throw const FormatException('O arquivo não traz a lista "devices".');
  }
  if (entries.length > kMaxImportedDevices) {
    throw const FormatException(
        'O arquivo tem mais de $kMaxImportedDevices equipamentos.');
  }
  final devices = <String, Device>{};
  var skipped = 0;
  for (final entry in entries) {
    final id = entry is Map ? entry['id'] : null;
    final alias = entry is Map ? entry['alias'] ?? '' : null;
    final group = entry is Map ? entry['group'] ?? '' : null;
    if (id is! String || alias is! String || group is! String) {
      skipped++;
      continue;
    }
    // A long name, which the rename dialog allows, is cut rather than losing the device.
    final device = Device(
        id: id.trim(),
        alias: _limited(normalizePeerText(alias)),
        group: _limited(normalizePeerText(group)));
    if (!isValidPeerId(device.id)) {
      skipped++;
      continue;
    }
    devices[device.id] = device;
  }
  return DeviceImport(devices.values.toList(), skipped);
}
