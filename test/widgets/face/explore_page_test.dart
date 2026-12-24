import 'dart:convert';

import 'package:aves/l10ngen/app_localizations.dart';
import 'package:aves/model/source/collection_source.dart';
import 'package:aves/widgets/face/explore_page.dart';
import 'package:flutter_chat_core/flutter_chat_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Gallery extends Fake implements CollectionSource;

void main() {
  testWidgets('取消会保留聊天，确认后只删除聊天记录，重开页面也不会恢复', (tester) async {
    tester.view.viewInsets = const FakeViewPadding(bottom: 120);
    addTearDown(tester.view.resetViewInsets);
    const key = 'china.explore.chat.v1';
    final saved = jsonEncode([const TextMessage(id: 'old', authorId: 'user', text: '上一段对话').toJson()]);
    SharedPreferences.setMockInitialValues({key: saved, 'other_setting': 'keep'});
    final prefs = await SharedPreferences.getInstance();
    Widget gallery() => Provider<CollectionSource>.value(
      value: _Gallery(),
      child: const MaterialApp(localizationsDelegates: AppLocalizations.localizationsDelegates, home: ExplorePage()),
    );
    await tester.pumpWidget(gallery());
    await tester.pumpAndSettle();
    expect(find.text('上一段对话', findRichText: true), findsOneWidget);
    await tester.tap(find.byTooltip('清空聊天记录'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(prefs.getString(key), saved);
    expect(find.text('上一段对话', findRichText: true), findsOneWidget);
    await tester.tap(find.byTooltip('清空聊天记录'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('清空'));
    await tester.pumpAndSettle();
    expect(prefs.containsKey(key), isFalse);
    expect(prefs.getString('other_setting'), 'keep');
    expect(find.text('上一段对话', findRichText: true), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(gallery());
    await tester.pumpAndSettle();
    expect(find.byTooltip('清空聊天记录'), findsOneWidget);
    expect(find.text('上一段对话', findRichText: true), findsNothing);
  });

  test('unfinished assistant response is omitted from saved chat history', () {
    const question = TextMessage(id: 'question', authorId: 'user', text: '去过哪里？');
    const pending = TextMessage(id: 'answer', authorId: 'assistant', text: '', metadata: {'pending': true});

    expect(chatHistoryMessages([question, pending]), [question]);
    expect(
      chatHistoryMessages([
        question,
        pending.copyWith(text: '杭州', metadata: {'modelAnswer': true}),
      ]),
      hasLength(2),
    );
  });

  test('saved photo groups merge within an answer and keep separate questions apart', () {
    const messages = <Message>[
      TextMessage(id: 'answer-1', authorId: 'assistant', text: '第一次回答'),
      CustomMessage(
        id: 'group-1',
        authorId: 'assistant',
        metadata: {
          'title': '杭州',
          'photoIds': [1, 2],
        },
      ),
      CustomMessage(
        id: 'group-2',
        authorId: 'assistant',
        metadata: {
          'title': '上海',
          'photoIds': [2, 3],
        },
      ),
      TextMessage(id: 'question-2', authorId: 'user', text: '另一个问题'),
      CustomMessage(
        id: 'group-3',
        authorId: 'assistant',
        metadata: {
          'title': '东京',
          'photoIds': [4],
        },
      ),
    ];

    final merged = mergeSavedPhotoGroups(messages);
    expect(merged, hasLength(4));
    expect((merged[1] as CustomMessage).metadata?['photoIds'], [1, 2, 3]);
    expect((merged[1] as CustomMessage).metadata?['title'], '本次查询结果');
    expect((merged.last as CustomMessage).metadata?['photoIds'], [4]);
  });
}
