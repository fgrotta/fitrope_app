import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fitrope_app/utils/certificate_alerts.dart';
import 'package:fitrope_app/pages/protected/admin_users_page.dart';
import 'package:fitrope_app/state/actions.dart';
import 'package:fitrope_app/state/state.dart';
import 'package:fitrope_app/state/store.dart';
import 'package:fitrope_app/types/fitrope_user.dart';
import 'package:flutter/material.dart';
import 'package:flutter_redux/flutter_redux.dart';
import 'package:flutter_test/flutter_test.dart';
import 'helpers/simulation_users.dart';

void main() {
  tearDown(() => store.dispatch(SetUserAction(null)));
  final users = List.generate(
      45,
      (i) => simUser(
          uid: 'u$i', role: 'User', name: 'Nome$i', email: 'u$i@test.it'));

  Future<dynamic> open(
      WidgetTester tester, Size size, List<FitropeUser> data) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    store.dispatch(SetUserAction(simUser(uid: 'admin', role: 'Admin')));
    await tester.pumpWidget(StoreProvider<AppState>(
        store: store,
        child: MaterialApp(
          home: Scaffold(body: AdminUsersPage(loadUsers: () async => data)),
        )));
    await tester.pump();
    return tester.state(find.byType(AdminUsersPage));
  }

  for (final size in [const Size(390, 900), const Size(1440, 1000)]) {
    testWidgets(
        'pages of twenty load immediately, preserve order and reset on search ($size)',
        (tester) async {
      final dynamic state = await open(tester, size, users);
      expect(state.displayedUsers.map((FitropeUser u) => u.uid).toList(),
          List.generate(20, (i) => 'u$i'));
      final ScrollController scroll = state.scrollController;
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await tester.pump();
      expect(state.displayedUsers, hasLength(40));
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await tester.pump();
      expect(state.displayedUsers, hasLength(45));
      expect(state.hasMore, isFalse);
      await tester.enterText(find.byType(TextField).first, 'Nome4');
      await tester.pump();
      expect(state.displayedUsers.map((FitropeUser u) => u.uid).toList(),
          ['u4', 'u40', 'u41', 'u42', 'u43', 'u44']);
      await tester.enterText(find.byType(TextField).first, '');
      await tester.pump();
      expect(state.displayedUsers, hasLength(20));
      expect(state.hasMore, isTrue);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
      'text combines with active, tag, plan, expiry and certificate filters',
      (tester) async {
    final now = DateTime.now();
    FitropeUser candidate(String id,
            {bool active = true,
            String tag = 'Open',
            int expires = 10,
            bool certificate = false,
            TipologiaIscrizione plan =
                TipologiaIscrizione.ABBONAMENTO_MENSILE}) =>
        FitropeUser(
          uid: id,
          email: '$id@test.it',
          name: 'Mario',
          lastName: id,
          courses: [],
          role: 'User',
          createdAt: now,
          isActive: active,
          tipologiaCorsoTags: [tag],
          tipologiaIscrizione: plan,
          fineIscrizione: Timestamp.fromDate(now.add(Duration(days: expires))),
          certificatoScadenza: certificate
              ? Timestamp.fromDate(now.add(const Duration(days: 100)))
              : null,
        );
    final dynamic state = await open(tester, const Size(1440, 1000), [
      candidate('match'),
      candidate('inactive', active: false),
      candidate('pt', tag: 'Personal Trainer'),
      candidate('later', expires: 60),
      candidate('healthy', certificate: true),
      candidate('annual', plan: TipologiaIscrizione.ABBONAMENTO_ANNUALE),
    ]);
    expect(tester.takeException(), isNull);
    state.selectedTagFilter = 'Open';
    state.selectedTipologiaFilter = TipologiaIscrizione.ABBONAMENTO_MENSILE;
    tester
        .widget<DropdownButtonFormField<AbbonamentoScadenzaListFilter>>(
          find.byWidgetPredicate((w) =>
              w is DropdownButtonFormField<AbbonamentoScadenzaListFilter>),
        )
        .onChanged!(AbbonamentoScadenzaListFilter.inScadenzaProssimi30Giorni);
    await tester.pump();
    expect(tester.takeException(), isNull);
    tester
        .widget<DropdownButtonFormField<CertificatoListFilter>>(
          find.byWidgetPredicate(
              (w) => w is DropdownButtonFormField<CertificatoListFilter>),
        )
        .onChanged!(CertificatoListFilter.mancante);
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.enterText(find.byType(TextField).first, ' MARIO ');
    await tester.pump();
    expect(
        state.displayedUsers.map((FitropeUser u) => u.uid).toList(), ['match']);
    await tester.enterText(find.byType(TextField).first, 'absent');
    await tester.pump();
    expect(state.displayedUsers, isEmpty);
    expect(state.hasMore, isFalse);
  });
}
