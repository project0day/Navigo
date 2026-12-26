/// Name, icon and colour of a saved place.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';
import '../core/place_icons.dart';
import '../core/strings.dart';
import '../places/address.dart';
import '../places/pin_names.dart';
import 'page_parts.dart';
import 'place_lists.dart';
import 'widgets.dart';

/// Saves [place] or changes the saved one at the same spot. Returns what is
/// stored now, null when nothing was changed or the place was removed.
Future<LuxPlace?> editPlace(BuildContext context, LuxPlace place) =>
    showLuxSheet<LuxPlace>(
      context: context,
      tag: 'place-editor',
      builder: (_) => _PlaceEditor(place: place),
    );

class _PlaceEditor extends StatefulWidget {
  const _PlaceEditor({required this.place});
  final LuxPlace place;

  @override
  State<_PlaceEditor> createState() => _PlaceEditorState();
}

class _PlaceEditorState extends State<_PlaceEditor> {
  late final LuxPlace? _saved =
      context.read<AppState>().favoriteAt(widget.place);
  late final TextEditingController _name = TextEditingController(
    text: _saved != null && !PinNames.isPin(_saved.name)
        ? _saved.name
        : _own
            ? ''
            : widget.place.name,
  );
  late String _icon = _saved?.icon ?? kDefaultPlaceIcon;
  late int _color = _saved?.colorIdx ?? 0;
  late final Set<String> _lists = {...?_saved?.lists};

  Future<void> _newList() async {
    final l = await editList(context);
    if (l != null && mounted) setState(() => _lists.add(l.id));
  }

  /// A bare point on the map: its address is no name yet.
  bool get _own => widget.place.kind == 'pin' || PinNames.isPin(widget.place.name);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  String get _where {
    final p = widget.place;
    final sub = _saved?.subtitle ?? p.subtitle;
    final addr = _own && !PinNames.isPin(p.name) && _saved == null
        ? '${p.name}, $sub'
        : sub;
    return addr.isEmpty ? Address.point(p.lat, p.lon) : addr;
  }

  Future<void> _save() async {
    final typed = _name.text.trim();
    final p = widget.place;
    final stored = LuxPlace(
      name: typed.isEmpty ? (_saved?.name ?? p.name) : typed,
      subtitle: _where,
      lat: p.lat,
      lon: p.lon,
      kind: 'favorite',
      colorIdx: _color,
      icon: _icon,
      category: p.category,
      lists: _lists.toList(),
    );
    HapticFeedback.lightImpact();
    await context.read<AppState>().saveFavorite(stored);
    if (mounted) Navigator.of(context).pop(stored);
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
              width: 54,
              height: 54,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              child: Icon(placeIcon(_icon),
                  size: 29, color: Colors.white, fill: 1),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    S.of(_saved == null ? 'placeNew' : 'placeEdit'),
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: t.onBackground,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _where,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: t.textMuted),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _name,
          autofocus: _own && _saved == null,
          maxLength: 60,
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
            hintText: S.of('placeHint'),
            hintStyle: TextStyle(
                color: t.textMuted, fontSize: 16, fontWeight: FontWeight.w500),
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide.none,
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide(color: t.primary, width: 1.8),
            ),
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              for (final l in context.watch<AppState>().lists)
                ListChip(
                  list: l,
                  on: _lists.contains(l.id),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _lists.remove(l.id) || _lists.add(l.id));
                  },
                ),
              ListChip.add(onTap: _newList),
            ],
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
            if (_saved != null) ...[
              Material(
                color: kLuxRed.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(16),
                child: IconButton(
                  tooltip: S.of('remove'),
                  constraints:
                      const BoxConstraints.tightFor(width: 52, height: 52),
                  icon: const Icon(Symbols.delete_rounded, color: kLuxRed),
                  onPressed: () async {
                    await context.read<AppState>().dropFavorite(widget.place);
                    if (context.mounted) Navigator.of(context).pop();
                  },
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
