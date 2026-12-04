import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bechi_player_prototype/imdb_rating.dart';

void main() {
  test(
    'IMDb scores accept API numeric strings without fabricating missing ratings',
    () {
      for (final value in [7.4, '7.4', ' 7.4 ']) {
        expect(imdbRatingLabel(value), '7,4');
      }
      expect(imdbRatingLabel('10.0'), '10,0');
      for (final value in [
        null,
        '',
        0,
        '0',
        'N/A',
        '7,4',
        false,
        double.nan,
        double.infinity,
        -1,
        10.1,
        {},
        [],
      ]) {
        expect(imdbRatingLabel(value), isNull);
      }
    },
  );
  testWidgets('IMDb badge labels its score and omits missing values', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: ImdbRatingBadge(rating: '8.2')),
      ),
    );
    expect(find.text('IMDb'), findsOneWidget);
    expect(find.text('8,2'), findsOneWidget);
    expect(find.bySemanticsLabel('IMDb: 8,2 de 10'), findsOneWidget);
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: ImdbRatingBadge(rating: null))),
    );
    expect(find.text('IMDb'), findsNothing);
    semantics.dispose();
  });
}
