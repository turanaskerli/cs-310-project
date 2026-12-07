import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:roommate_finder/widgets/matches/match_card.dart';

void main() {
  // A 1x1 PNG.
  const dataUrl =
      'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0'
      'lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';

  Future<void> pump(WidgetTester tester, String? url) => tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: MatchAvatar(photoUrl: url, name: 'Ayse Yilmaz'),
      ),
    ),
  );

  testWidgets('a photo stored as a data URL is shown from memory', (
    tester,
  ) async {
    await pump(tester, dataUrl);

    final image = tester.widget<Image>(find.byType(Image));
    expect(image.image, isA<MemoryImage>());
  });

  testWidgets('a normal link still loads from the network', (tester) async {
    await pump(tester, 'https://example.com/me.jpg');

    final image = tester.widget<Image>(find.byType(Image));
    expect(image.image, isA<NetworkImage>());
  });

  testWidgets('no photo shows the initials', (tester) async {
    await pump(tester, null);

    expect(find.byType(Image), findsNothing);
    expect(find.text('AY'), findsOneWidget);
  });
}
