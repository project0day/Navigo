/// Lists of saved places: chips to pick one, a sheet to make or change one.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';
import '../core/place_icons.dart';
import '../core/strings.dart';
import '../places/place_text.dart';
import 'page_parts.dart';
import 'widgets.dart';

String listTitle(PlaceList l) => l.name.isEmpty ? pt('list_${l.id}') : l.name;

Color listColor(PlaceList l) =>
    kFavPinColors[l.colorIdx.clamp(0, kFavPinColors.length - 1)];

class ListChip extends StatelessWidget {
  const ListChip({
    super.key,
    required PlaceList this.list,
    required this.on,
    required this.onTap,
    this.count,
  });

  const ListChip.add({super.key, required this.onTap})
      : list = null,
        on = false,
        count = null;

  /// The chip for everything that is saved.
  const ListChip.all({
    super.key,
    required this.on,
    required this.onTap,
    required int this.count,
  }) : list = null;

  final PlaceList? list;
  final bool on;
  final VoidCallback onTap;
  final int? count;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final l = list;
    final add = l == null && count == null;
    final color = l == null ? t.primary : listColor(l);
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: on ? color : t.surfaceAlt,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 9, 15, 9),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  add
                      ? Symbols.add_rounded
                      : l == null
                          ? Symbols.bookmarks_rounded
                          : placeIcon(l.icon),
                  size: 19,
                  fill: on ? 1 : 0,
                  color: on ? Colors.white : color,
                ),
                const SizedBox(width: 7),
                Text(
                  [
                    if (add)
                      pt('listNew')
                    else if (l == null)
                      pt('listAll')
                    else
                      listTitle(l),
                    if ((count ?? 0) > 0) '$count',
                  ].join('  '),
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: on ? Colors.white : t.onBackground,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Makes a list or changes [list]. Null when nothing was saved.
Future<PlaceList?> editList(BuildContext context, [PlaceList? list]) =>
    showLuxSheet<PlaceList>(
      context: context,
      tag: 'list-editor',
      builder: (_) => _ListEditor(list: list),
    );

class _ListEditor extends StatefulWidget {
  const _ListEditor({this.list});
  final PlaceList? list;

  @override
  State<_ListEditor> createState() => _ListEditorState();
}

class _ListEditorState extends State<_ListEditor> {
  late final _name = TextEditingController(
      text: widget.list == null ? '' : listTitle(widget.list!));
  late String _icon = widget.list?.icon ?? kDefaultPlaceIcon;
  late int _color = widget.list?.colorIdx ?? 0;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    final typed = _name.text.trim();
    if (typed.isEmpty) return;
    final old = widget.list;
    final l = PlaceList(
      id: old?.id ?? DateTime.now().microsecondsSinceEpoch.toRadixString(36),
      // An untouched ready-made name goes on following the language.
      name: old != null && old.name.isEmpty && typed == listTitle(old)
          ? ''
          : typed,
      icon: _icon,
      colorIdx: _color,
    );
    HapticFeedback.lightImpact();
    context.read<AppState>().saveList(l);
    Navigator.of(context).pop(l);
  }

  Future<void> _drop() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(pt('listDrop')),
        content: Text(pt('listDropAsk')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d, false),
            child: Text(S.of('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(d, true),
            child: Text(S.of('remove')),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    await context.read<AppState>().dropList(widget.list!.id);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final color = kFavPinColors[_color.clamp(0, kFavPinColors.length - 1)];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                  color: color, borderRadius: BorderRadius.circular(15)),
              child: Icon(placeIcon(_icon),
                  size: 26, color: Colors.white, fill: 1),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                pt(widget.list == null ? 'listNew' : 'listEdit'),
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: t.onBackground,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _name,
          autofocus: widget.list == null,
          maxLength: 40,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _save(),
          cursorColor: t.primary,
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w600,
            color: t.onBackground,
          ),
          decoration: InputDecoration(
            counterText: '',
            filled: true,
            fillColor: t.surfaceAlt,
            hintText: pt('listName'),
            hintStyle: TextStyle(color: t.textMuted, fontSize: 16),
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: 108,
          child: GridView.count(
            crossAxisCount: 2,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            scrollDirection: Axis.horizontal,
            children: [
              for (final e in kPlaceIcons.entries)
                IconTile(
                  id: e.key,
                  icon: e.value,
                  on: e.key == _icon,
                  color: color,
                  onTap: () => setState(() => _icon = e.key),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        ColorDots(value: _color, onChanged: (i) => setState(() => _color = i)),
        const SizedBox(height: 18),
        Row(
          children: [
            if (widget.list != null) ...[
              Material(
                color: kLuxRed.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(16),
                child: IconButton(
                  tooltip: pt('listDrop'),
                  constraints:
                      const BoxConstraints.tightFor(width: 52, height: 52),
                  icon: const Icon(Symbols.delete_rounded, color: kLuxRed),
                  onPressed: _drop,
                ),
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: PrimaryButton(
                label: S.of('placeSave'),
                icon: Symbols.check_rounded,
                onTap: _save,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class IconTile extends StatelessWidget {
  const IconTile({
    super.key,
    required this.id,
    required this.icon,
    required this.on,
    required this.color,
    required this.onTap,
  });

  final String id;
  final IconData icon;
  final bool on;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return Semantics(
      button: true,
      selected: on,
      label: id,
      child: GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          decoration: BoxDecoration(
            color: on ? color : t.surfaceAlt,
            borderRadius: BorderRadius.circular(15),
          ),
          child: Icon(
            icon,
            size: 25,
            fill: on ? 1 : 0,
            color: on ? Colors.white : t.onBackground.withValues(alpha: 0.78),
          ),
        ),
      ),
    );
  }
}

class ColorDots extends StatelessWidget {
  const ColorDots({super.key, required this.value, required this.onChanged});
  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          for (final (i, c) in kFavPinColors.indexed)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                HapticFeedback.selectionClick();
                onChanged(i);
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: 42,
                height: 42,
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: i == value ? c : Colors.transparent,
                    width: 2.6,
                  ),
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(color: c, shape: BoxShape.circle),
                  child: i == value
                      ? const Icon(Symbols.check_rounded,
                          size: 19, color: Colors.white)
                      : null,
                ),
              ),
            ),
        ],
      );
}
