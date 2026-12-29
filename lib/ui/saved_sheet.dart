library;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';
import '../core/place_icons.dart';
import '../core/strings.dart';
import '../places/place_text.dart';
import 'place_editor.dart';
import 'place_lists.dart';
import 'page_parts.dart' show openLuxPage;
import 'widgets.dart';

/// What the caller should do with the returned place.
enum SavedAction { show, route }

class SavedPick {
  const SavedPick(this.place, this.action);
  final LuxPlace place;
  final SavedAction action;
}

Future<SavedPick?> showSavedSheet(BuildContext context) => showLuxSheet(
      context: context,
      tag: 'saved',
      builder: (_) => const SavedSheet(),
    );

/// The same list as a page of its own, opened from the settings.
Future<SavedPick?> openSavedPage(BuildContext context) => openLuxPage<SavedPick>(context, const _SavedPage());

class _SavedPage extends StatelessWidget {
  const _SavedPage();

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: luxThemeOf(context).background,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 0),
            child: DefaultTextStyle.merge(
              style: TextStyle(color: luxThemeOf(context).onBackground),
              child: const SavedSheet(page: true),
            ),
          ),
        ),
      );
}

class SavedSheet extends StatefulWidget {
  const SavedSheet({super.key, this.page = false});
  final bool page;

  @override
  State<SavedSheet> createState() => _SavedSheetState();
}

class _SavedSheetState extends State<SavedSheet> {
  String? _list;
  final _wave = Wave();

  void _show(String? id) => setState(() {
        _list = id;
        _wave.again();
      });

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final state = context.watch<AppState>();
    final list = state.lists.where((l) => l.id == _list).firstOrNull;
    final entries = <_SavedEntry>[
      if (list == null) ...[
        if (state.home != null) _SavedEntry(state.home!, SavedKind.home),
        if (state.work != null) _SavedEntry(state.work!, SavedKind.work),
      ],
      for (final f in list == null ? state.favorites : state.inList(list.id))
        _SavedEntry(f, SavedKind.favorite),
    ];

    return Column(
      mainAxisSize: widget.page ? MainAxisSize.max : MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: t.primary.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(13),
              ),
              child: Icon(
                  list == null ? Symbols.star_rounded : placeIcon(list.icon),
                  color: list == null ? t.primary : listColor(list)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                list == null ? S.of('favorites') : listTitle(list),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (list != null)
              IconButton(
                tooltip: pt('listEdit'),
                onPressed: () => editList(context, list),
                icon: const Icon(Symbols.edit_rounded, size: 21),
              ),
            IconButton(
              tooltip: S.of('close'),
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Symbols.close_rounded),
            ),
          ],
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              ListChip.all(
                on: list == null,
                count: state.favorites.length,
                onTap: () => _show(null),
              ),
              for (final l in state.lists)
                ListChip(
                  list: l,
                  on: l.id == _list,
                  count: state.inList(l.id).length,
                  onTap: () => _show(l.id),
                ),
              ListChip.add(onTap: () async {
                final l = await editList(context);
                if (l != null && mounted) setState(() => _list = l.id);
              }),
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (entries.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 30),
            child: Column(
              children: [
                Icon(Symbols.star_border_rounded, size: 44, color: t.outline),
                const SizedBox(height: 10),
                Text(
                  list == null ? S.of('emptyFavorites') : pt('listEmpty'),
                  style: TextStyle(color: t.textMuted, fontSize: 14),
                ),
                const SizedBox(height: 6),
                Text(
                  list == null ? S.of('emptyFavoritesHint') : pt('listHint'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: t.textMuted, fontSize: 12.5),
                ),
              ],
            ),
          )
        else
          (widget.page ? Expanded.new : Flexible.new)(
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: entries.length,
              itemBuilder: (context, i) {
                final e = entries[i];
                return _wave(i, key: ValueKey('$_list|${e.kind.name}|${e.place.lat},${e.place.lon}'), _SavedRow(
                  entry: e,
                  onShow: () => Navigator.of(context)
                      .pop(SavedPick(e.place, SavedAction.show)),
                  onRoute: () => Navigator.of(context)
                      .pop(SavedPick(e.place, SavedAction.route)),
                  onDelete: () async {
                    final removed = await context.read<AppState>().removeSaved(e.place);
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).hideCurrentSnackBar();
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          removed ? S.of('removed') : S.of('nothingRemoved'),
                        ),
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                  },
                ));
              },
            ),
          ),
      ],
    );
  }
}

enum SavedKind { home, work, favorite }

class _SavedEntry {
  const _SavedEntry(this.place, this.kind);
  final LuxPlace place;
  final SavedKind kind;
}

class _SavedRow extends StatelessWidget {
  const _SavedRow({
    required this.entry,
    required this.onShow,
    required this.onRoute,
    required this.onDelete,
  });

  final _SavedEntry entry;
  final VoidCallback onShow;
  final VoidCallback onRoute;
  final Future<void> Function() onDelete;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final (icon, accent) = switch (entry.kind) {
      SavedKind.home => (Symbols.home_rounded, const Color(0xFF2E9E62)),
      SavedKind.work => (Symbols.work_rounded, const Color(0xFFE2543E)),
      // v5.8: the favorite keeps its chosen pin color.
      SavedKind.favorite => (
          placeIcon(entry.place.icon),
          kFavPinColors[entry.place.colorIdx.clamp(0, kFavPinColors.length - 1)],
        ),
    };
    final subtitle = entry.place.subtitle.isEmpty
        ? '${entry.place.lat.toStringAsFixed(5)}, ${entry.place.lon.toStringAsFixed(5)}'
        : entry.place.subtitle;
    return ListTile(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      leading: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: accent,
          shape: BoxShape.circle,
        ),
        child: Icon(icon, size: 21, color: Colors.white, fill: 1),
      ),
      title: Text(
        entry.place.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: t.onBackground, fontWeight: FontWeight.w600),
      ),
      subtitle: Text(
        subtitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: t.textMuted, fontSize: 12.5),
      ),
      onTap: onShow,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (entry.kind == SavedKind.favorite)
            IconButton(
              tooltip: S.of('placeEdit'),
              icon: const Icon(Symbols.edit_rounded, size: 20),
              color: t.textMuted,
              onPressed: () => editPlace(context, entry.place),
            ),
          IconButton(
            tooltip: S.of('routeTo'),
            icon: const Icon(Symbols.navigation_rounded, size: 20),
            color: t.primary,
            onPressed: onRoute,
          ),
          IconButton(
            tooltip: S.of('remove'),
            icon: const Icon(Symbols.delete_outline_rounded, size: 21),
            color: t.textMuted,
            onPressed: onDelete,
          ),
        ],
      ),
    );
  }
}
