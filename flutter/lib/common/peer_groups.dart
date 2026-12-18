/// Separates a group from the rest of a peer name: "S Maria - Recepção" is in "S Maria".
const kPeerGroupSeparator = ' - ';

/// The group [name] is in: the text before its first " - ", or null when there is none.
String? peerGroupOf(String name) {
  final index = name.indexOf(kPeerGroupSeparator);
  if (index < 0) return null;
  final group = name.substring(0, index).trim();
  return group.isEmpty ? null : group;
}

class PeerGroup<T> {
  /// The first spelling met, or null for the items in no group.
  final String? name;
  final List<T> items;

  PeerGroup(this.name, this.items);

  /// The same for every spelling of the name, so "S Maria" and "s maria" are one group.
  String get key => name?.toLowerCase() ?? '';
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

/// Splits [items] by the group of [nameOf], keeping their order inside each group. Named groups
/// come first, sorted ignoring case and accents; the items in no group come last.
List<PeerGroup<T>> groupByName<T>(List<T> items, String Function(T) nameOf) {
  final groups = <String, PeerGroup<T>>{};
  final ungrouped = <T>[];
  for (final item in items) {
    final name = peerGroupOf(nameOf(item));
    if (name == null) {
      ungrouped.add(item);
    } else {
      groups
          .putIfAbsent(name.toLowerCase(), () => PeerGroup(name, []))
          .items
          .add(item);
    }
  }
  final result = groups.values.toList()
    ..sort((a, b) => _sortKey(a.name!).compareTo(_sortKey(b.name!)));
  if (ungrouped.isNotEmpty) result.add(PeerGroup(null, ungrouped));
  return result;
}
