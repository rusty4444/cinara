import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/focus/focusable_wrapper.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/ids.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_server_client.dart';
import 'package:plezy/media/server_capabilities.dart';
import 'package:plezy/providers/trackers_provider.dart';
import 'package:plezy/services/plex_client.dart';
import 'package:plezy/services/plex_community_client.dart';
import 'package:plezy/widgets/rating_bottom_sheet.dart';
import 'package:provider/provider.dart';

import '../test_helpers/io_fakes.dart';
import '../test_helpers/media_items.dart';
import '../test_helpers/prefs.dart';
import '../test_helpers/theme.dart';

class _Server implements MediaServerClient {
  @override
  ServerCapabilities get capabilities => ServerCapabilities.jellyfin;
  @override
  MediaBackend get backend => MediaBackend.jellyfin;
  @override
  ServerId get serverId => ServerId('server');
  @override
  String get serverName => 'TV';
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Plex extends _Server implements PlexClient {
  @override
  ServerCapabilities get capabilities => ServerCapabilities.plex;
  @override
  MediaBackend get backend => MediaBackend.plex;
  @override
  String? plexAccountToken = 'account';
  @override
  bool isOfflineMode = false;
  final ratings = <double>[];
  Completer<void>? pending;
  @override
  Future<void> rate(MediaItem item, double rating) async {
    ratings.add(rating);
    await pending?.future;
  }
}

class _Community extends PlexCommunityClient {
  Future<PlexOwnReview?>? result;
  int loads = 0;
  PlexCommunityException? failure;
  final saves = <({String? id, String text, int rating, bool spoilers})>[];

  @override
  Future<PlexOwnReview?> fetchOwnReview({required String metadataId, required String accountToken}) {
    loads++;
    expect(metadataId, 'movie1');
    expect(accountToken, 'account');
    return result ?? Future.value();
  }

  @override
  Future<PlexOwnReview> saveReview({
    required String metadataId,
    required String accountToken,
    String? reviewId,
    required String message,
    required int rating,
    bool hasSpoilers = false,
  }) async {
    expect(metadataId, 'movie1');
    expect(accountToken, 'account');
    saves.add((id: reviewId, text: message, rating: rating, spoilers: hasSpoilers));
    if (failure != null) throw failure!;
    return PlexOwnReview(id: reviewId ?? 'created', message: message, rating: rating, hasSpoilers: hasSpoilers);
  }
}

void main() {
  late _Community community;
  late _Plex plex;
  late int changes;
  const existing = PlexOwnReview(id: 'existing', message: 'Great ending', rating: 7, hasSpoilers: true);

  setUp(() {
    resetSharedPreferencesForTest();
    LocaleSettings.setLocaleSync(AppLocale.en);
    community = _Community();
    plex = _Plex();
    changes = 0;
  });

  Future<void> open(
    WidgetTester tester, {
    MediaServerClient? server,
    String? guid = 'plex://movie/movie1',
    double rating = 8,
  }) async {
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => TrackersProvider(httpClientFactory: () => FakeHttpClient(200, const <int>[])),
        child: MaterialApp(
          theme: ThemeData(extensions: const [testMonoTokens]),
          home: Scaffold(
            body: RatingBottomSheet(
              item: testMediaItem(guid: guid, userRating: rating),
              serverClient: server ?? plex,
              communityClient: community,
              onPlexReviewChanged: () => changes++,
            ),
          ),
        ),
      ),
    );
  }

  Future<void> edit(WidgetTester tester) async {
    await tester.pump();
    await tester.tap(find.text('Plex review'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> submit(WidgetTester tester, String text, {String button = 'Post'}) async {
    await tester.enterText(find.byType(EditableText), text);
    await tester.tap(find.text(button));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> focusServer(WidgetTester tester) async {
    final wrapper = find.ancestor(of: find.text(t.rateSheet.server), matching: find.byType(FocusableWrapper));
    tester.widget<FocusableWrapper>(wrapper.first).focusNode!.requestFocus();
    await tester.pump();
  }

  for (final kind in ['Jellyfin', 'no GUID', 'offline', 'empty token']) {
    testWidgets('hidden for $kind', (tester) async {
      if (kind == 'offline') plex.isOfflineMode = true;
      if (kind == 'empty token') plex.plexAccountToken = '';
      await open(
        tester,
        server: kind == 'Jellyfin' ? _Server() : plex,
        guid: kind == 'no GUID' ? null : 'plex://movie/movie1',
      );
      expect(find.text('Plex review'), findsNothing);
      expect(community.loads, 0);
    });
  }

  testWidgets('first frame has the row and spinner; existing review keeps its spoiler flag', (tester) async {
    final pending = Completer<PlexOwnReview?>();
    community.result = pending.future;
    await open(tester);
    expect(find.text('Plex review'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    pending.complete(existing);
    await tester.pump();
    await tester.pump();
    expect(find.text(existing.message), findsOneWidget);
    await edit(tester);
    expect(tester.widget<EditableText>(find.byType(EditableText)).controller.text, existing.message);
    await submit(tester, 'Changed ending', button: 'Save');
    expect(community.saves.single, (id: 'existing', text: 'Changed ending', rating: 8, spoilers: true));
    expect(changes, 1);
  });

  testWidgets('unrated items require stars before opening the editor', (tester) async {
    await open(tester, rating: 0);
    await edit(tester);
    expect(find.text('Rate it first, then write a review.'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    expect(community.saves, isEmpty);
  });

  testWidgets('validates trimmed text, creates then edits using the returned id', (tester) async {
    await open(tester);
    await edit(tester);
    await submit(tester, '  short  ');
    expect(find.text('Write at least 7 characters.'), findsOneWidget);
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(community.saves, isEmpty);
    await submit(tester, '  Great movie  ');
    await tester.pumpAndSettle();
    expect(community.saves.single, (id: null, text: 'Great movie', rating: 8, spoilers: false));
    expect(find.text('Great movie'), findsOneWidget);
    expect(changes, 1);
    await edit(tester);
    await submit(tester, 'Even better', button: 'Save');
    expect(community.saves.last.id, 'created');
    expect(changes, 2);
  });

  testWidgets('D-pad navigates to review and posting waits for the shown half-star change', (tester) async {
    plex.pending = Completer<void>();
    await open(tester);
    await focusServer(tester);
    for (final key in [LogicalKeyboardKey.arrowRight, LogicalKeyboardKey.arrowDown, LogicalKeyboardKey.arrowLeft]) {
      await tester.sendKeyEvent(key);
      await tester.pump();
    }
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'rating_plex_review');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await submit(tester, 'New film review');
    expect(plex.ratings, [9]);
    expect(community.saves, isEmpty);
    plex.pending!.complete();
    await tester.pumpAndSettle();
    expect(community.saves.single.rating, 9);
    expect(plex.ratings, [9]);
  });

  testWidgets('closing the sheet while stars are saving never posts a review', (tester) async {
    plex.pending = Completer<void>();
    await open(tester);
    await focusServer(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump(const Duration(milliseconds: 650));
    expect(plex.ratings, [9]);
    await edit(tester);
    await submit(tester, 'Do not publish');
    await tester.pumpWidget(const SizedBox.shrink());
    plex.pending!.complete();
    await tester.pump();
    expect(community.saves, isEmpty);
    expect(changes, 0);
  });

  testWidgets('failed lookup retries instead of creating a duplicate', (tester) async {
    final pending = Completer<PlexOwnReview?>();
    community.result = pending.future;
    await open(tester);
    pending.completeError(const PlexCommunityException());
    await tester.pumpAndSettle();
    expect(find.text(t.rateSheet.reviewLoadFailed), findsOneWidget);
    community.result = Future.value(existing);
    await edit(tester);
    expect(community.loads, 2);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text(existing.message), findsOneWidget);
  });

  for (final limited in [true, false]) {
    testWidgets('post error appears on row and snackbar (rate limited: $limited)', (tester) async {
      community.failure = PlexCommunityException(rateLimited: limited);
      await open(tester);
      await edit(tester);
      await submit(tester, 'A long review');
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text(limited ? t.rateSheet.reviewRateLimited : t.rateSheet.reviewFailed), findsNWidgets(2));
      expect(changes, 0);
    });
  }
}
