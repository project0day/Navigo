/// French addresses on the device: what is there, adding and removing.
library;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../core/strings.dart';
import '../offline/address_book.dart';
import '../places/place_text.dart';
import '../places/search_text.dart';
import 'page_parts.dart';
import 'widgets.dart';

String _mb(int bytes) => '${(bytes / 1048576).toStringAsFixed(1)} MB';

class AddressSection extends StatefulWidget {
  const AddressSection({super.key});

  @override
  State<AddressSection> createState() => _AddressSectionState();
}

class _AddressSectionState extends State<AddressSection> {
  final _book = AddressBook.I;

  @override
  void initState() {
    super.initState();
    _book.load().catchError((_) {});
  }

  void _failed(String name) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('${S.of('downloadFailed')}: $name'),
        behavior: SnackBarBehavior.floating,
      ));
  }

  Future<void> _add() async {
    final d = await showLuxSheet<(String, String)>(
      context: context,
      tag: 'departments',
      builder: (_) => const _Departments(),
    );
    if (d == null) return;
    try {
      await _book.download(d.$1, d.$2);
    } catch (_) {
      _failed(d.$2);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _book,
        builder: (context, _) {
          final t = luxThemeOf(context);
          final have = _book.installed.entries.toList()
            ..sort((a, b) => a.key.compareTo(b.key));
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LuxSection(pt('addrTitle'),
                  trailing: have.isEmpty ? null : '${have.length}'),
              LuxCard(
                child: Column(
                  children: [
                    for (final e in have) ...[
                      LuxItemRow(
                        leading: const LuxIconTile(
                            Symbols.signpost_rounded, kLuxGreen),
                        title: '${e.key} · ${e.value.$1}',
                        subtitle: _mb(e.value.$2),
                        action: LuxActionButton(
                          icon: Symbols.delete_rounded,
                          color: kLuxRed,
                          tooltip: S.of('deleteRegion'),
                          onTap: () => _book.remove(e.key),
                        ),
                      ),
                      const LuxDivider(),
                    ],
                    for (final e in _book.busy.entries)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                        child: Row(
                          children: [
                            Expanded(
                              child: LinearProgressIndicator(
                                value: e.value >= 1 ? null : e.value,
                                minHeight: 6,
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Text(
                              e.value >= 1
                                  ? pt('addrPack')
                                  : '${e.key} · ${(e.value * 100).round()}%',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: t.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    InkWell(
                      onTap: _add,
                      child: LuxItemRow(
                        leading:
                            LuxIconTile(Symbols.add_rounded, t.primary),
                        title: pt('addrAdd'),
                        subtitle: pt('addrHint'),
                        action: const SizedBox.shrink(),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      );
}

class _Departments extends StatefulWidget {
  const _Departments();

  @override
  State<_Departments> createState() => _DepartmentsState();
}

class _DepartmentsState extends State<_Departments> {
  final Future<List<(String, String)>> _all = AddressBook.I.departments();
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.7,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            pt('addrTitle'),
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: t.onBackground,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            onChanged: (v) => setState(() => _q = fold(v)),
            cursorColor: t.primary,
            style: TextStyle(fontSize: 16, color: t.onBackground),
            decoration: InputDecoration(
              filled: true,
              fillColor: t.surfaceAlt,
              hintText: pt('addrFind'),
              hintStyle: TextStyle(color: t.textMuted),
              prefixIcon: Icon(Symbols.search_rounded, color: t.textMuted),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: FutureBuilder(
              future: _all,
              builder: (context, snap) {
                if (snap.hasError) {
                  return Center(child: Text(S.of('downloadFailed')));
                }
                if (!snap.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final list = [
                  for (final d in snap.data!)
                    if (!AddressBook.I.installed.containsKey(d.$1) &&
                        (d.$1.toLowerCase().startsWith(_q) ||
                            fold(d.$2).contains(_q)))
                      d,
                ];
                return ListView.builder(
                  itemCount: list.length,
                  itemBuilder: (_, i) => _DepartmentRow(
                    key: ValueKey(list[i].$1),
                    code: list[i].$1,
                    name: list[i].$2,
                    onTap: () => Navigator.of(context).pop(list[i]),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _DepartmentRow extends StatefulWidget {
  const _DepartmentRow({
    super.key,
    required this.code,
    required this.name,
    required this.onTap,
  });
  final String code, name;
  final VoidCallback onTap;

  @override
  State<_DepartmentRow> createState() => _DepartmentRowState();
}

class _DepartmentRowState extends State<_DepartmentRow> {
  static final Map<String, int> _sizes = {};

  @override
  void initState() {
    super.initState();
    if (_sizes.containsKey(widget.code)) return;
    AddressBook.I.size(widget.code).then((n) {
      _sizes[widget.code] = n;
      if (mounted) setState(() {});
    }).catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final size = _sizes[widget.code];
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 6),
      onTap: widget.onTap,
      leading: SizedBox(
        width: 40,
        child: Text(
          widget.code,
          style: TextStyle(
              fontSize: 16, fontWeight: FontWeight.w800, color: t.primary),
        ),
      ),
      title: Text(widget.name,
          style: TextStyle(
              fontWeight: FontWeight.w600, color: t.onBackground)),
      trailing: Text(size == null ? '' : _mb(size),
          style: TextStyle(fontSize: 13, color: t.textMuted)),
    );
  }
}
