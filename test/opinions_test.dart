import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:navigo/core/app_state.dart';
import 'package:navigo/core/strings.dart';
import 'package:navigo/places/opinions.dart';
import 'package:navigo/places/site_picture.dart';
import 'package:navigo/ui/opinion_parts.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map _said(String q, num rating, String text, {double lat = 45.76}) => {
      'payload': {
        'iat': 1798037703,
        'sub': 'geo:$lat,4.835?q=${Uri.encodeQueryComponent(q)}&u=30',
        'rating': rating,
        'opinion': text,
        'metadata': {'nickname': 'Ann'},
        'images': [
          {'src': 'https://files.example/a'},
        ],
      },
      'geo': {
        'coordinates': {'lat': lat, 'lon': 4.835},
      },
    };

void main() {
  test('reviews of this very place only', () {
    final list = OpinionService.parseReviews({
      'reviews': [
        _said('Café du Port', 80, ''),
        _said('Café du Port', 100, 'Great'),
        _said('Hôtel du Lac', 20, 'Bad'),
        _said('Café du Port', 20, 'Another town', lat: 45.79),
        {'payload': null},
      ],
    }, 45.76, 4.835, 'Café du Port');
    expect([for (final r in list) r.stars], [5, 4]);
    expect(list.first.text, 'Great');
    expect(list.first.photos, ['https://files.example/a']);
    final o = Opinions(reviews: list, hygiene: Hygiene.good, checked: list.first.at);
    expect(Opinions.fromJson(o.toJson()).toJson(), o.toJson());
    expect(o.stars, 4.5);
  });

  test('the latest inspection', () {
    Map row(String n, String s, String d) => {
          'app_libelle_etablissement': n,
          'synthese_eval_sanit': s,
          'date_inspection': '${d}T00:00:00+00:00',
        };
    final body = {
      'results': [
        row('CAFE DU PORT', 'A améliorer', '2025-02-01'),
        row('CAFE DU PORT', 'Très satisfaisant', '2026-08-31'),
        row('BELLA CIAO', 'A corriger de manière urgente', '2026-09-01'),
      ],
    };
    final got = OpinionService.parseInspection(body, 'Café du Port')!;
    expect(got.$1, Hygiene.excellent);
    expect(got.$2.year, 2026);
    expect(OpinionService.parseInspection(body, 'Chez Paul'), isNull);
  });

  test('the picture of a website, never its logo', () {
    final base = Uri.parse('https://a.fr/menu/');
    expect(
      SitePicture.pick(
          '<meta property="og:image" content="/img/logo.png">'
          "<meta content='/img/room.jpg?a=1&amp;b=2' property='og:image'/>",
          base),
      ['https://a.fr/img/room.jpg?a=1&b=2'],
    );
    expect(SitePicture.pick('<meta name="description" content="x">', base),
        isEmpty);
    expect(
      SitePicture.pick(
          '<meta property="og:image" content="/img/room-1024x683.jpg">'
          '<script type="application/ld+json">{"@graph":['
          '{"@type":"Restaurant","logo":"/l.jpg",'
          '"image":["/img/room.jpg",{"url":"/img/dish.jpg"}]},'
          '{"@type":"Product","image":"/img/cup.jpg"}]}</script>',
          base),
      ['https://a.fr/img/room-1024x683.jpg', 'https://a.fr/img/dish.jpg'],
    );
  });

  testWidgets('reviews open in full', (t) async {
    SharedPreferences.setMockInitialValues({'lux.lang': 'ru'});
    S.current = const Locale('ru');
    final o = Opinions(
      reviews: [
        for (var i = 0; i < 4; i++)
          Review(stars: 5.0 - i, at: DateTime(2026, 12, 1), text: 'Text $i'),
      ],
      hygiene: Hygiene.good,
      checked: DateTime(2026, 8, 31),
    );
    await t.pumpWidget(ChangeNotifierProvider(
      create: (_) => AppState(),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(fontFamily: 'Roboto'),
        home: Scaffold(
          body: ListView(padding: const EdgeInsets.all(20), children: [
            HygieneRow(level: o.hygiene!, at: o.checked!),
            ReviewsCard(opinions: o),
          ]),
        ),
      ),
    ));
    await t.pump();
    expect(find.text('Text 2'), findsNothing);
    await t.tap(find.text('Показать все: 4'));
    await t.pump();
    expect(find.text('Text 3'), findsOneWidget);
    expect(find.textContaining('31.08.2026'), findsOneWidget);
  });
}
