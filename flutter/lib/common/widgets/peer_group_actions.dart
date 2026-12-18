import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../common.dart';
import '../../consts.dart';
import '../../models/platform_model.dart';
import '../peer_groups.dart';
import 'dialog.dart';

/// Peer id to the group it was put in, saved as a local option.
RxMap<String, String>? _peerGroups;
RxMap<String, String> get peerGroups {
  _peerGroups ??=
      decodePeerGroups(bind.getLocalFlutterOption(k: kOptionPeerGroups)).obs;
  return _peerGroups!;
}

/// Larger than any list of devices; a bigger file is not one.
const _kMaxImportFileBytes = 5 * 1024 * 1024;

Future<void> _updatePeerGroups(Map<String, String> groups) async {
  peerGroups.assignAll(groups);
  await bind.setLocalFlutterOption(
      k: kOptionPeerGroups, v: jsonEncode(Map.of(peerGroups)));
}

// An existing group keeps its spelling: "s maria" joins "S Maria".
String _spellingOf(String name) {
  final key = peerGroupKey(name);
  for (final existing in peerGroupNames(peerGroups)) {
    if (peerGroupKey(existing) == key) return existing;
  }
  return normalizePeerText(name);
}

String _count(int n, String singular, String plural) =>
    '$n ${n == 1 ? singular : plural}';

/// Puts [ids] in [group], or takes them out of any group when it is blank.
Future<void> setPeersGroup(Iterable<String> ids, String group) async {
  final name = _spellingOf(group);
  final updated = Map.of(peerGroups);
  for (final id in ids) {
    if (name.isEmpty) {
      updated.remove(id);
    } else {
      updated[id] = name;
    }
  }
  await _updatePeerGroups(updated);
}

/// Drops the group of peers deleted from the list, so a group cannot outlive its devices.
Future<void> forgetPeerGroups(Iterable<String> ids) async {
  final gone = ids.where(peerGroups.containsKey).toSet();
  if (gone.isEmpty) return;
  await _updatePeerGroups(
      Map.of(peerGroups)..removeWhere((id, _) => gone.contains(id)));
}

/// The group of each of [ids], to choose from or to change.
void showPeerGroupDialog(List<String> ids) {
  final current = ids.map((id) => peerGroups[id] ?? '').toSet();
  final controller =
      TextEditingController(text: current.length == 1 ? current.first : '');
  final names = peerGroupNames(peerGroups);
  gFFI.dialogManager.show((setState, close, context) {
    apply(String group) async {
      close();
      await setPeersGroup(ids, group);
      showToast(translate('Successful'));
    }

    submit() => apply(controller.text);

    return CustomAlertDialog(
      title: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.folder_copy_outlined, color: MyTheme.accent),
          Text(ids.length == 1
                  ? 'Grupo'
                  : 'Grupo de ${_count(ids.length, 'equipamento', 'equipamentos')}')
              .paddingOnly(left: 10),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: controller,
            autofocus: true,
            maxLength: kMaxPeerTextLength,
            decoration: const InputDecoration(
              labelText: 'Nome do grupo',
              hintText: 'Ex.: S Maria',
              helperText: 'Digite um grupo novo ou escolha um abaixo.',
            ),
            onSubmitted: (_) => submit(),
          ).workaroundFreezeLinuxMint(),
          if (names.isNotEmpty)
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 160),
              child: SingleChildScrollView(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: names
                      .map((name) => ActionChip(
                            label: Text(name),
                            onPressed: () => apply(name),
                          ))
                      .toList(),
                ),
              ),
            ).paddingOnly(top: 8),
        ],
      ),
      actions: [
        if (current.any((group) => group.isNotEmpty))
          dialogButton('Tirar do grupo',
              icon: const Icon(Icons.folder_off_outlined),
              onPressed: () => apply(''),
              isOutline: true),
        dialogButton('Cancel',
            icon: const Icon(Icons.close_rounded),
            onPressed: close,
            isOutline: true),
        dialogButton('OK',
            icon: const Icon(Icons.done_rounded), onPressed: submit),
      ],
      onSubmit: submit,
      onCancel: close,
    );
  });
}

void showRenamePeerGroupDialog(PeerGroup group) {
  renameDialog(
    oldName: group.name ?? '',
    onSubmit: (newName) async {
      final typed = normalizePeerText(newName);
      if (typed.isEmpty || typed == group.name) return;
      // A new spelling of the same group is kept; another group's name joins that group.
      final name =
          peerGroupKey(typed) == group.key ? typed : _spellingOf(typed);
      await _updatePeerGroups({
        for (final e in peerGroups.entries)
          e.key: peerGroupKey(e.value) == group.key ? name : e.value
      });
    },
  );
}

/// Takes the members of [group] out of it. No device is deleted.
void showUngroupDialog(PeerGroup group) {
  gFFI.dialogManager.show((setState, close, context) {
    submit() async {
      close();
      await _updatePeerGroups({
        for (final e in peerGroups.entries)
          if (peerGroupKey(e.value) != group.key) e.key: e.value
      });
    }

    return CustomAlertDialog(
      title: Text('Desfazer o grupo "${group.name}"?'),
      content: Text('Os equipamentos dele voltam para "Sem grupo". '
          'Nenhum equipamento é apagado.'),
      actions: [
        dialogButton('Cancel',
            icon: const Icon(Icons.close_rounded),
            onPressed: close,
            isOutline: true),
        dialogButton('Desfazer grupo',
            icon: const Icon(Icons.folder_off_outlined), onPressed: submit),
      ],
      onSubmit: submit,
      onCancel: close,
    );
  });
}

void _showError(String text) {
  msgBoxCommon(gFFI.dialogManager, 'Error', Text(text), [
    dialogButton('OK', onPressed: () => gFFI.dialogManager.dismissAll()),
  ]);
}

/// Saves every known device, with its alias and group, to a file chosen by the user. Desktop
/// only: the file picker can save files nowhere else.
Future<void> exportDevices() async {
  try {
    final raw = await bind.mainLoadRecentPeersForAb(filter: '');
    final peers = raw.isEmpty ? const [] : jsonDecode(raw) as List;
    final devices = [
      for (final p in peers)
        if (p is Map && p['id'] is String)
          Device(
            id: p['id'],
            alias: p['alias'] is String ? p['alias'] : '',
            group: peerGroups[p['id']] ?? '',
          )
    ];
    if (devices.isEmpty) {
      showToast('Não há equipamentos para exportar.');
      return;
    }
    var path = await FilePicker.platform.saveFile(
      dialogTitle: 'Exportar equipamentos',
      fileName: 'quinyxdesk-equipamentos.json',
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    if (path == null) return;
    if (!path.toLowerCase().endsWith('.json')) path = '$path.json';
    await File(path).writeAsString(encodeDevices(devices));
    showToast(
        '${_count(devices.length, 'equipamento exportado', 'equipamentos exportados')}.');
  } catch (e) {
    _showError('Não foi possível exportar os equipamentos: $e');
  }
}

/// Reads a file from [exportDevices] and, once confirmed, applies it.
Future<void> importDevices() async {
  final DeviceImport read;
  try {
    // Mobile hands over the bytes and filters by MIME type, which a .json received in a chat
    // may lack, so it takes any file; desktop reads the path once the size is checked.
    final picked = await FilePicker.platform.pickFiles(
      dialogTitle: 'Importar equipamentos',
      type: isDesktop ? FileType.custom : FileType.any,
      allowedExtensions: isDesktop ? ['json'] : null,
      withData: !isDesktop,
    );
    final file = picked?.files.single;
    if (file == null) return;
    if (file.size > _kMaxImportFileBytes) {
      throw const FormatException(
          'O arquivo é grande demais para uma lista de equipamentos.');
    }
    final bytes = file.bytes ?? await File(file.path!).readAsBytes();
    read = decodeDevices(utf8.decode(bytes, allowMalformed: true));
  } on FormatException catch (e) {
    _showError(e.message);
    return;
  } catch (e) {
    _showError('Não foi possível ler o arquivo: $e');
    return;
  }
  if (read.devices.isEmpty) {
    _showError('O arquivo não traz nenhum equipamento válido.');
    return;
  }
  gFFI.dialogManager.show((setState, close, context) {
    submit() async {
      close();
      try {
        await _applyImport(read.devices);
        showToast(
            '${_count(read.devices.length, 'equipamento importado', 'equipamentos importados')}.');
      } catch (e) {
        _showError('A importação parou no meio: $e');
      }
    }

    final groups = read.groupCount;
    return CustomAlertDialog(
      title: const Text('Importar equipamentos'),
      content: Text([
        '${_count(read.devices.length, 'equipamento', 'equipamentos')}'
            '${groups > 0 ? ' em ${_count(groups, 'grupo', 'grupos')}' : ''}.',
        if (read.skipped > 0)
          '${_count(read.skipped, 'entrada inválida será ignorada', 'entradas inválidas serão ignoradas')}.',
        'Apelidos e grupos preenchidos no arquivo substituem os atuais desses '
            'equipamentos; os vazios mantêm o que já existe.',
        'Os equipamentos entram nos Favoritos.',
      ].join('\n\n')),
      actions: [
        dialogButton('Cancel',
            icon: const Icon(Icons.close_rounded),
            onPressed: close,
            isOutline: true),
        dialogButton('Importar',
            icon: const Icon(Icons.download_rounded), onPressed: submit),
      ],
      onSubmit: submit,
      onCancel: close,
    );
  });
}

Future<void> _applyImport(List<Device> devices) async {
  showToast(
      'Importando ${_count(devices.length, 'equipamento', 'equipamentos')}...');
  for (final device in devices) {
    // Every write moves the peer to the top of the recent list, so an alias already set is
    // left alone.
    if (device.alias.isNotEmpty &&
        bind.mainGetPeerOptionSync(id: device.id, key: 'alias') !=
            device.alias) {
      await bind.mainSetPeerAlias(id: device.id, alias: device.alias);
    } else if (!await bind.mainPeerExists(id: device.id)) {
      // Writing an empty option still creates the peer's file, which the lists are read from.
      await bind.mainSetPeerOption(id: device.id, key: 'alias', value: '');
    }
  }
  final spelling = {
    for (final name in peerGroupNames(peerGroups)) peerGroupKey(name): name
  };
  await _updatePeerGroups({
    ...peerGroups,
    for (final device in devices)
      if (device.group.isNotEmpty)
        device.id: spelling.putIfAbsent(
            peerGroupKey(device.group), () => device.group),
  });
  final favs = (await bind.mainGetFav()).toList();
  final known = favs.toSet();
  favs.addAll(devices.map((d) => d.id).where(known.add));
  await bind.mainStoreFav(favs: favs);
  bind.mainLoadRecentPeers();
  bind.mainLoadFavPeers();
}
