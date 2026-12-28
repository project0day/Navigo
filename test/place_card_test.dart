import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:navigo/core/app_state.dart';
import 'package:navigo/offline/pack.dart';
import 'package:navigo/places/opening_hours.dart';
import 'package:navigo/places/place_hours.dart';
import 'package:navigo/ui/go_buttons.dart';
import 'package:navigo/ui/place_parts.dart';
import 'package:navigo/ui/place_sheet.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('opening hours', () {
    final sat = DateTime(2026, 12, 26, 12);
    List<Span> on(String raw, DateTime day) =>
        OpeningHours.parse(raw, now: sat, country: 'fr')!.spansOn(day);
    final mon = DateTime(2026, 12, 28), sun = DateTime(2026, 12, 27);

    test('rules after a comma', () {
      const raw = 'Mo-Fr 09:00-20:00, Sa 09:30-19:00';
      expect(on(raw, mon), [(540, 1200)]);
      expect(on(raw, sat), [(570, 1140)]);
      expect(on(raw, sun), isEmpty);
      expect(on('Mo-Fr 09:30-13:00, Mo-We 14:00-18:00', mon), [
        (570, 780),
        (840, 1080),
      ]);
    });
    test('a break taken out of the day', () {
      expect(on('Mo-Sa 11:00-19:00; Mo 13:00-14:00 closed', mon), [
        (660, 780),
        (840, 1140),
      ]);
    });
    test('seasons, dates and holidays', () {
      const raw =
          'Oct-Mar: Mo-Su 10:00-17:00; Apr-Sep: Mo-Su 10:00-19:00; '
          'PH off; Dec 27-28 off';
      expect(on(raw, sat), [(600, 1020)]);
      expect(on(raw, DateTime(2026, 6, 2)), [(600, 1140)]);
      expect(on(raw, mon), isEmpty);
      expect(on(raw, DateTime(2027, 1, 1)), isEmpty);
      expect(OpeningHours.easter(2027), DateTime(2027, 3, 28));
      expect(on('We[1] 10:00-12:00', DateTime(2026, 12, 2)), isNotEmpty);
      expect(on('We[1] 10:00-12:00', DateTime(2026, 12, 9)), isEmpty);
    });
    test('past midnight', () {
      final h = OpeningHours.parse(
        'Mo-Fr 19:00-02:00; Sa 19:00-04:00',
        now: sat,
      )!;
      expect(h.at(DateTime(2026, 12, 26, 1)).open, isTrue);
      expect(h.at(DateTime(2026, 12, 27, 3)).change, DateTime(2026, 12, 27, 4));
      final all = OpeningHours.parse('24/7')!;
      expect(
        (all.allDay, all.at(sat).open, all.at(sat).change),
        (true, true, null),
      );
    });
    test('what is not clear is not guessed', () {
      for (final raw in [
        '"on appointment"',
        'Mo-Tu; Th-Su',
        'sunrise-sunset',
        'Mo-Fr',
        'closed',
        'week 10-20 Mo 10:00-12:00',
        '25:99-12:00',
      ]) {
        expect(OpeningHours.parse(raw), isNull, reason: raw);
      }
    });
    test('the door at the time of arrival', () {
      final h = OpeningHours.parse('Mo-Sa 09:00-12:30,14:00-18:00', now: sat)!;
      ArrivalKind? go(int hour, int min, int trip) {
        final now = DateTime(2026, 12, 26, hour, min);
        return arrivalCheck(
          h,
          now.add(Duration(minutes: trip)),
          now: now,
        )?.kind;
      }

      expect(go(15, 0, 60), isNull);
      expect(go(17, 0, 45), ArrivalKind.tight);
      expect(go(17, 0, 70), ArrivalKind.closed);
      expect(go(13, 0, 90), ArrivalKind.opens);
      expect(go(20, 0, 30), ArrivalKind.closed);
    });
  });

    testWidgets('nothing moves, even when a neighbour answers first', (t) async {
      RegionPacks.I.use();
      SharedPreferences.setMockInitialValues({'lux.lang': 'ru'});
      final st = AppState();
      await t.pump();
      t.view.physicalSize = const Size(1080, 2400);
      t.view.devicePixelRatio = 2.75;
      addTearDown(t.view.reset);
      final web = MockClient((q) async {
        if (q.url.host != 'nominatim.openstreetmap.org') {
          return http.Response('', 404);
        }
        await Future<void>.delayed(const Duration(milliseconds: 1500));
        if (q.url.path == '/reverse' ) {
          return http.Response(
            jsonEncode({'name': 'Bank', 'address': {}}),
            200,
          );
        }
        final found = {
          'name': 'Musée',
          'osm_type': 'way',
          'osm_id': 1,
          'address': {
            'road': 'Rue de Rivoli',
            'house_number': '1',
            'city': 'Paris',
            'country_code': 'fr',
          },
          'extratags': {
            'opening_hours': 'Mo,We-Fr 09:00-18:00, Sa,Su 00:00-24:00',
            'phone': '+33 1 00 00 00 00',
            'website': 'https://example.org',
          },
        };
        return http.Response.bytes(
          utf8.encode(jsonEncode(q.url.path == '/search' ? [found] : found)),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });
      await http.runWithClient(() async {
        await t.pumpWidget(
          ChangeNotifierProvider.value(
            value: st,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              home: Scaffold(
                backgroundColor: const Color(0xFFDCE6EC),
                body: Builder(
                  builder: (c) => TextButton(
                    onPressed: () => showPlaceSheet(
                      c,
                      LuxPlace(
                        name: 'Musée',
                        subtitle: 'museum',
                        lat: 48.86,
                        lon: 2.33,
                        kind: 'poi',
                      ),
                      onRoute: (_) {},
                      onFrom: (_) {},
                    ),
                    child: const Text('go'),
                  ),
                ),
              ),
            ),
          ),
        );
        await t.tap(find.text('go'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 600));
        expect(t.takeException(), isNull);
        final before = t.getTopLeft(find.byType(GoButtons));
        final strip = t.getTopLeft(find.byType(PhotoStrip));
        expect(find.byType(HoursLine), findsNothing);
        for (var i = 0; i < 12; i++) {
          await t.pump(const Duration(milliseconds: 500));
        }
        expect(find.byType(HoursLine), findsOneWidget);
        expect(t.getTopLeft(find.byType(GoButtons)), before);
        expect(t.getTopLeft(find.byType(PhotoStrip)), strip);
        // A pull opens it to the top, another one down closes it.
        await t.drag(
          find.byType(GoButtons),
          const Offset(0, -330),
          warnIfMissed: false,
        );
        for (var i = 0; i < 12; i++) {
          await t.pump(const Duration(milliseconds: 100));
        }
        expect(t.getTopLeft(find.byType(GoButtons)).dy, lessThan(200));
        expect(find.byType(HoursCard), findsOneWidget);
        // Past the top the spring must not show the map under the card.
      final pull = await t.startGesture(const Offset(200, 60));
      for (var i = 0; i < 10; i++) {
        await pull.moveBy(const Offset(0, -20));
        await t.pump(const Duration(milliseconds: 16));
      }
      await pull.up();
      for (var i = 0; i < 12; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      await t.ensureVisible(find.byTooltip('Закрыть'));
      await t.pump();
      await t.tap(find.byTooltip('Закрыть'));
        for (var i = 0; i < 12; i++) {
          await t.pump(const Duration(milliseconds: 100));
        }
        expect(find.byType(GoButtons), findsNothing);
        expect(t.takeException(), isNull);
        await t.pump(const Duration(seconds: 30));
      }, () => web);
    });
}
