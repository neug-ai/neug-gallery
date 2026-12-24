import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:aves/model/entry/entry.dart';
import 'package:aves/model/explore/photo_search_repository.dart';
import 'package:aves/ref/mime_types.dart';
import 'package:aves/widgets/face/gallery_media.dart';
import 'package:aves/services/explore/qwen_chat_service.dart';
import 'package:aves/services/explore/visual_event_service.dart';
import 'package:aves/services/explore/wan_vlog_service.dart';
import 'package:aves/widgets/common/basic/draggable_scrollbar/notifications.dart';
import 'package:aves/widgets/common/basic/scaffold.dart';
import 'package:aves/widgets/common/extensions/build_context.dart';
import 'package:aves/widgets/common/fx/modern_gallery_surface.dart';
import 'package:aves/widgets/face/caption_search_page.dart';
import 'package:aves/widgets/navigation/nav_bar/nav_bar.dart';
import 'package:flutter_chat_core/flutter_chat_core.dart';
import 'package:flutter_chat_ui/flutter_chat_ui.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

class ExplorePage extends StatefulWidget {
  static const routeName = '/explore';

  const new({super.key});

  @override
  State<ExplorePage> createState() => _ExplorePageState();
}

class _ExplorePageState extends State<ExplorePage> {
  static const _historyKey = 'china.explore.chat.v1';
  final _chat = InMemoryChatController();
  QwenChatService? _service;
  int _nextId = 0;
  bool _busy = false;
  bool _allowChat = false;
  bool _ready = false;
  String? _analysisProgress;

  @override
  void initState() {
    super.initState();
    unawaited(_restore());
    unawaited(_resumeVlogs());
  }

  Future<void> _resumeVlogs() async {
    final service = WanVlogService();
    try {
      await service.resumePendingJobs();
    } catch (error) {
      debugPrint('Vlog task resume failed: $error');
    } finally {
      service.dispose();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _service ??= QwenChatService(NeugPhotoSearchRepository(context.gallery));
  }

  @override
  void dispose() {
    _service?.dispose();
    _chat.dispose();
    super.dispose();
  }

  String _id() => '${DateTime.now().microsecondsSinceEpoch}-${_nextId++}';

  Future<void> _restore() async {
    try {
      final saved = (await SharedPreferences.getInstance()).getString(_historyKey);
      if (!mounted) return;
      if (saved != null) {
        final messages = (jsonDecode(saved) as List).map((item) => Message.fromJson(Map<String, dynamic>.from(item as Map))).toList();
        await _chat.setMessages(mergeSavedPhotoGroups(messages), animated: false);
        final context = <Map<String, Object?>>[];
        TextMessage? question;
        for (final message in messages) {
          if (message is! TextMessage) continue;
          if (message.authorId == 'user') {
            question = message;
          } else if (question != null && message.metadata?['modelAnswer'] == true) {
            context.addAll([
              {'role': 'user', 'content': question.text},
              {'role': 'assistant', 'content': message.text},
            ]);
            question = null;
          }
        }
        _service?.restoreHistory(context);
      }
    } catch (error) {
      debugPrint('Explore chat restore failed: $error');
    }
    if (!mounted) return;
    if (_chat.messages.isEmpty) await _chat.insertMessage(_welcome());
    if (mounted) setState(() => _ready = true);
  }

  TextMessage _welcome() => TextMessage(
    id: _id(),
    authorId: 'assistant',
    createdAt: DateTime.now().toUtc(),
    text: QwenChatService.apiKey.isEmpty ? '点上方的筛选图标，按人物和地点找照片。放大镜可以搜索照片描述。联网问答需要另行配置 QWEN_API_KEY。' : '从照片里找回忆。试着问：哪些城市我去过不止一次，但每次同行的人不同？\n\n在图集页可先用端侧模型给照片打标签，然后试着问“找出我拍的海边照片”。右上角的星星按钮可以选择月份，在你确认后发送缩略图给千问分析。',
  );

  Future<void> _clearHistory() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('清空聊天记录？'),
        content: const Text('这会删除本机探索页的全部对话。相册里的照片和标注都会保留。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('清空')),
        ],
      ),
    );
    if (!mounted || confirmed != true || !_ready || _busy) return;
    setState(() => _ready = false);
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.remove(_historyKey)) throw StateError('shared preferences rejected chat removal');
      if (!mounted) return;
      _service?.restoreHistory([]);
      await _chat.setMessages([_welcome()], animated: false);
    } catch (error) {
      debugPrint('Explore chat clear failed: $error');
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('聊天记录清空失败，请重试')));
    } finally {
      if (mounted) setState(() => _ready = true);
    }
  }

  Future<void> _save() async {
    try {
      final messages = chatHistoryMessages(_chat.messages);
      // shortcut: keep the latest 100 messages in preferences; move to a dedicated store if chat history grows large.
      final recent = messages.length > 100 ? messages.skip(messages.length - 100) : messages;
      final saved = await (await SharedPreferences.getInstance()).setString(_historyKey, jsonEncode(recent.map((message) => message.toJson()).toList()));
      if (!saved) throw StateError('shared preferences rejected chat history');
    } catch (error) {
      debugPrint('Explore chat save failed: $error');
      if (mounted) ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('聊天记录保存失败')));
    }
  }

  Future<void> _addText(String text, {String author = 'assistant', bool modelAnswer = false}) async {
    await _chat.insertMessage(TextMessage(id: _id(), authorId: author, createdAt: DateTime.now().toUtc(), text: text, metadata: {if (modelAnswer) 'modelAnswer': true}));
    await _save();
  }

  Future<void> _send(String text) async {
    if (text.trim().isEmpty) return;
    if (!_ready) return;
    if (QwenChatService.apiKey.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('未配置聊天服务。可以用上方的筛选或描述搜索在本机查找照片。')));
      return;
    }
    if (!_allowChat) {
      final accepted = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('使用联网相册助手？'),
          content: Text('本次会话将向 ${Uri.parse(QwenChatService.baseUrl).host} 发送问题和匹配的照片摘要，可能包括人物姓名、城市、日期、标签和描述。文字问答不会发送原图。'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('继续')),
          ],
        ),
      );
      if (!mounted || accepted != true) return;
      _allowChat = true;
    }
    final wasBusy = _busy;
    if (!wasBusy) setState(() => _busy = true);
    await _addText(text, author: 'user');
    if (wasBusy) {
      await _addText('上一条查询仍在进行，请稍后再试。');
      return;
    }
    final pending = TextMessage(id: _id(), authorId: 'assistant', createdAt: DateTime.now().toUtc(), text: '', metadata: const {'pending': true});
    try {
      await _chat.insertMessage(pending);
      final reply = await _service!.ask(text.trim());
      if (!mounted) return;
      await _chat.updateMessage(pending, pending.copyWith(text: reply.text, metadata: {'modelAnswer': true}));
      for (final group in reply.groups) {
        await _chat.insertMessage(CustomMessage(id: _id(), authorId: 'assistant', createdAt: DateTime.now().toUtc(), metadata: {'title': group.title, 'photoIds': group.photos.map((photo) => photo.id).toList()}));
      }
      await _save();
    } catch (error) {
      if (mounted) {
        await _chat.updateMessage(pending, pending.copyWith(text: '$error', metadata: const {}));
        await _save();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _analyzeMonth() async {
    if (_busy || !_ready) return;
    final available = <DateTime>{};
    for (final photo in context.gallery.visibleEntries) {
      final taken = photo.sourceDateTakenMillis;
      if (taken == null || !MimeTypes.isImage(photo.mimeType)) continue;
      final date = DateTime.fromMillisecondsSinceEpoch(taken);
      available.add(DateTime(date.year, date.month));
    }
    if (available.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('没有带拍摄时间的照片')));
      return;
    }
    final months = available.toList()..sort((a, b) => b.compareTo(a));
    String label(DateTime date) => '${date.year} 年 ${date.month} 月';
    final month = await showModalBottomSheet<DateTime>(
      context: context,
      useSafeArea: true,
      builder: (context) => ListView.builder(
        itemCount: months.length,
        itemBuilder: (context, i) => ListTile(title: Text(label(months[i])), onTap: () => Navigator.pop(context, months[i])),
      ),
    );
    if (month == null || !mounted) return;
    final selected = label(month);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('分析 $selected 的照片？'),
        content: const Text('将该月最多 24 张照片的缩略图发送给已配置的千问接口。原图不会上传；视觉描述和推定事件保存在应用私有 NeuG 数据库。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('开始分析')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _analysisProgress = '正在准备照片';
    });
    await _addText('分析 $selected 的照片并生成旅行合集', author: 'user');
    final pending = TextMessage(id: _id(), authorId: 'assistant', createdAt: DateTime.now().toUtc(), text: '', metadata: const {'pending': true});
    final analyzer = VisualEventService(context.gallery);
    try {
      await _chat.insertMessage(pending);
      final result = await analyzer.analyzeMonth(
        month,
        onProgress: (done, total) {
          if (mounted) setState(() => _analysisProgress = '正在分析照片 $done/$total');
        },
      );
      if (!mounted) return;
      final groups = await NeugPhotoSearchRepository(context.gallery).searchEvents(from: month, to: DateTime(month.year, month.month + 1, 0));
      if (!mounted) return;
      await _chat.updateMessage(pending, pending.copyWith(text: '已分析 ${result.photoCount} 张照片，生成 ${result.titles.length} 个推定事件。无 GPS 的风景照也按拍摄时间参与聚合；可以继续问“$selected 有哪些旅行事件？”', metadata: const {}));
      for (final group in groups.groups) {
        await _chat.insertMessage(CustomMessage(id: _id(), authorId: 'assistant', createdAt: DateTime.now().toUtc(), metadata: {'title': group.title, 'photoIds': group.photos.map((photo) => photo.id).toList()}));
      }
      await _save();
    } catch (error) {
      debugPrint('Visual event analysis failed: $error');
      if (mounted) {
        await _chat.updateMessage(pending, pending.copyWith(text: '视觉分析未完成。已处理照片的描述会保留，请稍后重试。', metadata: const {}));
        await _save();
      }
    } finally {
      analyzer.dispose();
      if (mounted) {
        setState(() {
          _busy = false;
          _analysisProgress = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final messageStyle = theme.textTheme.bodyLarge!.copyWith(color: colors.onSurface);
    final chatTheme = ChatTheme.fromThemeData(theme).copyWith(
      typography: ChatTypography.fromThemeData(theme).copyWith(bodyMedium: messageStyle),
      shape: BorderRadius.circular(22),
    );
    final markdownStyle = MarkdownStyleSheet(
      p: messageStyle,
      pPadding: EdgeInsets.zero,
      a: messageStyle.copyWith(color: colors.primary),
      code: messageStyle.copyWith(fontFamily: 'monospace', fontSize: 13),
      listBullet: messageStyle,
      blockquote: messageStyle,
      tableHead: messageStyle.copyWith(fontWeight: FontWeight.w700),
      tableBody: messageStyle,
      h1: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
      h2: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
      h3: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
      h4: messageStyle.copyWith(fontWeight: FontWeight.w700),
      h5: messageStyle.copyWith(fontWeight: FontWeight.w700),
      h6: messageStyle.copyWith(fontWeight: FontWeight.w700),
      blockSpacing: 8,
    );
    return AvesScaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Text(context.l10n.modernGalleryExplore),
        actions: [
          IconButton(
            key: const ValueKey('open-photo-filter'),
            tooltip: '按人物、地点和标签筛选',
            icon: const Icon(Icons.tune),
            onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const _FilterPhotos())),
          ),
          IconButton(
            tooltip: '搜索照片描述',
            icon: const Icon(LucideIcons.search),
            onPressed: () {
              final source = context.gallery;
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => CaptionSearchPage(
                    search: NeugPhotoSearchRepository(source).searchCaptions,
                    thumbnail: (context, entry) => galleryThumbnail(context, entry, 56),
                    openPhoto: openGalleryPhoto,
                  ),
                ),
              );
            },
          ),
          IconButton(
            tooltip: '清空聊天记录',
            icon: const Icon(LucideIcons.trash2),
            onPressed: _ready && !_busy ? _clearHistory : null,
          ),
          if (QwenChatService.apiKey.isNotEmpty)
            IconButton(
              onPressed: _busy || !_ready ? null : () => unawaited(_analyzeMonth()),
              icon: const Icon(LucideIcons.sparkles, size: 18),
              tooltip: '按月分析照片',
            ),
        ],
      ),
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color.alphaBlend(colors.primary.withValues(alpha: dark ? .04 : .02), colors.surface),
              colors.surface,
            ],
          ),
        ),
        child: Padding(
          padding: EdgeInsets.only(bottom: keyboardOpen || context.usesPhotoKit ? 0 : AppBottomNavBar.chinaHeight + MediaQuery.paddingOf(context).bottom),
          child: Column(
            children: [
              ValueListenableBuilder<WanVlogProgress?>(
                valueListenable: WanVlogService.progress,
                builder: (context, status, _) {
                  if (status == null) return const SizedBox.shrink();
                  return Semantics(
                    liveRegion: true,
                    child: Container(
                      margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(color: colors.surfaceContainerHigh, borderRadius: BorderRadius.circular(20)),
                      child: Row(
                        children: [
                          Icon(status.busy ? LucideIcons.hourglass : LucideIcons.clapperboard, size: 20, color: colors.primary),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  status.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                                ),
                                Text(status.stage, style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
                              ],
                            ),
                          ),
                          if (!status.busy) IconButton(onPressed: () => WanVlogService.progress.value = null, icon: const Icon(LucideIcons.x), tooltip: '关闭提示'),
                        ],
                      ),
                    ),
                  );
                },
              ),
              Expanded(
                child: !_ready
                    ? const Center(child: CircularProgressIndicator())
                    : Chat(
                        chatController: _chat,
                        theme: chatTheme,
                        backgroundColor: Colors.transparent,
                        currentUserId: 'user',
                        resolveUser: (id) async => User(id: id, name: id == 'user' ? '我' : '相册助手'),
                        onMessageSend: (text) => unawaited(_send(text)),
                        builders: Builders(
                          composerBuilder: (_) => Composer(
                            hintText: '询问照片、地点或人物',
                            sendButtonDisabled: _busy,
                            left: 12,
                            right: 12,
                            bottom: 0,
                            sigmaX: 0,
                            sigmaY: 0,
                            handleSafeArea: false,
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            backgroundColor: Colors.transparent,
                            inputFillColor: colors.surfaceContainerHigh.withValues(alpha: dark ? .70 : .76),
                            inputBorder: OutlineInputBorder(
                              borderSide: BorderSide.none,
                              borderRadius: BorderRadius.circular(28),
                            ),
                            sendIcon: DecoratedBox(
                              decoration: BoxDecoration(color: colors.primary, shape: BoxShape.circle),
                              child: Padding(
                                padding: const EdgeInsets.all(8),
                                child: Icon(LucideIcons.arrowUp, size: 20, color: colors.onPrimary),
                              ),
                            ),
                            sendIconColor: colors.onPrimary,
                          ),
                          scrollToBottomBuilder: (_, _, _) => const SizedBox.shrink(),
                          chatMessageBuilder: (context, message, index, animation, child, {isRemoved, required isSentByMe, groupStatus}) => ChatMessage(
                            message: message,
                            index: index,
                            animation: animation,
                            isRemoved: isRemoved,
                            groupStatus: groupStatus,
                            horizontalPadding: 18,
                            verticalPadding: 13,
                            verticalGroupedPadding: 3,
                            child: child,
                          ),
                          textMessageBuilder: (context, message, index, {required isSentByMe, groupStatus}) {
                            if (isSentByMe) {
                              return SimpleTextMessage(
                                message: message,
                                index: index,
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                borderRadius: const BorderRadius.only(
                                  topLeft: Radius.circular(22),
                                  topRight: Radius.circular(8),
                                  bottomLeft: Radius.circular(22),
                                  bottomRight: Radius.circular(22),
                                ),
                                constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .78),
                                sentBackgroundColor: colors.primary.withValues(alpha: dark ? .24 : .12),
                                sentTextStyle: messageStyle,
                                showTime: false,
                                showStatus: false,
                              );
                            }
                            final pending = message.metadata?['pending'] == true;
                            return ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 560),
                              child: SizedBox(
                                width: MediaQuery.sizeOf(context).width - 40,
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    CircleAvatar(
                                      radius: 15,
                                      backgroundColor: colors.primary.withValues(alpha: .14),
                                      child: Icon(LucideIcons.sparkles, size: 16, color: colors.primary),
                                    ),
                                    const SizedBox(width: 12),
                                    Flexible(
                                      fit: pending ? FlexFit.loose : FlexFit.tight,
                                      child: ModernGallerySurface(
                                        padding: const EdgeInsets.fromLTRB(15, 13, 15, 14),
                                        onImage: true,
                                        viewerChrome: true,
                                        borderRadius: const BorderRadius.only(
                                          topLeft: Radius.circular(8),
                                          topRight: Radius.circular(22),
                                          bottomLeft: Radius.circular(22),
                                          bottomRight: Radius.circular(22),
                                        ),
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              '相册助手',
                                              style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600, color: colors.onSurfaceVariant),
                                            ),
                                            const SizedBox(height: 8),
                                            if (pending)
                                              Semantics(
                                                label: '相册助手正在思考',
                                                liveRegion: true,
                                                child: Row(
                                                  mainAxisSize: MainAxisSize.min,
                                                  children: [
                                                    Text(_analysisProgress ?? '正在思考', style: messageStyle.copyWith(color: colors.onSurfaceVariant)),
                                                    const SizedBox(width: 10),
                                                    IsTypingIndicator(size: 5, color: colors.onSurfaceVariant),
                                                  ],
                                                ),
                                              )
                                            else
                                              MarkdownBody(data: message.text, selectable: true, styleSheet: markdownStyle),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                          customMessageBuilder: (context, message, index, {required isSentByMe, groupStatus}) {
                            final title = message.metadata?['title'];
                            final ids = message.metadata?['photoIds'];
                            if (title is! String || ids is! List) return const SizedBox.shrink();
                            return Padding(
                              padding: const EdgeInsets.only(left: 32),
                              child: _PhotoGroupCard(
                                group: PhotoGroup(title, [
                                  for (final id in ids)
                                    if (id is int) PhotoEvidence(id, null, null, const {}),
                                ]),
                              ),
                            );
                          },
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: keyboardOpen || context.usesPhotoKit ? null : const AppBottomNavBar(events: Stream<DraggableScrollbarEvent>.empty()),
      extendBody: true,
    );
  }
}

List<Message> chatHistoryMessages(List<Message> messages) => messages.where((message) => message.metadata?['pending'] != true).toList();

List<Message> mergeSavedPhotoGroups(List<Message> messages) {
  final merged = <Message>[];
  for (final message in messages) {
    final ids = message is CustomMessage ? (message.metadata?['photoIds']) : null;
    final previous = merged.isEmpty ? null : merged.last;
    final previousIds = previous is CustomMessage ? (previous.metadata?['photoIds']) : null;
    if (ids is List && previous is CustomMessage && previousIds is List) {
      merged[merged.length - 1] = previous.copyWith(
        metadata: {
          ...?previous.metadata,
          'title': '本次查询结果',
          'photoIds': {...previousIds.whereType<int>(), ...ids.whereType<int>()}.toList(),
        },
      );
    } else {
      merged.add(message);
    }
  }
  return merged;
}

class _PhotoGroupCard extends StatelessWidget {
  final PhotoGroup group;

  const new({required this.group});

  @override
  Widget build(BuildContext context) {
    final visible = {for (final entry in context.gallery.visibleEntries) entry.id: entry};
    final photos = [
      for (final item in group.photos)
        if (visible[item.id] case final AvesEntry entry) entry,
    ];
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      elevation: 0,
      color: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: .5)),
      ),
      child: InkWell(
        onTap: photos.length > 3
            ? () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => _ExplorePhotosPage(title: group.title, photos: photos),
                ),
              )
            : null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: SizedBox(
            width: MediaQuery.sizeOf(context).width * .82,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (photos.isNotEmpty)
                  SizedBox(
                    width: double.infinity,
                    height: 168,
                    child: Row(
                      children: [
                        for (final entry in photos.take(photos.length > 3 ? 1 : 3))
                          Expanded(
                            child: InkWell(
                              onTap: photos.length > 3 ? null : () => openGalleryPhoto(context, photos, entry),
                              child: galleryThumbnail(context, entry, photos.length > 3 ? 360 : 168),
                            ),
                          ),
                      ],
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              group.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 3),
                            Text(photos.isEmpty ? '照片已被隐藏或删除' : '${photos.length} 张照片', style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
                          ],
                        ),
                      ),
                      if (photos.length > 3) Icon(LucideIcons.chevronRight, color: colors.onSurfaceVariant),
                    ],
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

class _ExplorePhotosPage extends StatefulWidget {
  final String title;
  final List<AvesEntry> photos;

  const new({required this.title, required this.photos});

  @override
  State<_ExplorePhotosPage> createState() => _ExplorePhotosPageState();
}

class _ExplorePhotosPageState extends State<_ExplorePhotosPage> {
  File? _vlog;
  bool _pending = false;
  bool _working = false;
  String? _progress;

  @override
  void initState() {
    super.initState();
    unawaited(_loadVlog());
  }

  Future<void> _loadVlog() async {
    final service = WanVlogService();
    try {
      final video = await service.cachedFile(widget.photos);
      final pending = video == null && await service.hasPendingTask(widget.photos);
      if (mounted) {
        setState(() {
          _vlog = video;
          _pending = pending;
        });
      }
    } finally {
      service.dispose();
    }
  }

  Future<void> _openVlog() async {
    if (_working) return;
    if (_vlog case final File video) {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => _VlogPlayerPage(video: video, title: widget.title),
        ),
      );
      return;
    }
    if (!_pending) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('生成旅行 Vlog？'),
          content: const Text('将最多 10 张照片缩略图发送给阿里云百炼，生成约 30 秒、720P 视频。按北京地域公开原价估算约 ¥18，实际以账户计费为准。生成画面可能改变人物或场景；视频保存在应用私有目录。'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
            TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('开始生成')),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    setState(() {
      _working = true;
      _progress = '正在准备视频';
    });
    final service = WanVlogService();
    try {
      final video = await service.generate(
        widget.photos,
        widget.title,
        onProgress: (value) {
          if (mounted) {
            setState(() {
              _progress = value;
              _pending = true;
            });
          }
        },
      );
      if (!mounted) return;
      setState(() {
        _vlog = video;
        _pending = false;
      });
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => _VlogPlayerPage(video: video, title: widget.title),
        ),
      );
    } catch (error) {
      final pending = await service.hasPendingTask(widget.photos);
      if (mounted) {
        setState(() => _pending = pending);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
      }
    } finally {
      service.dispose();
      if (mounted) {
        setState(() {
          _working = false;
          _progress = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AvesScaffold(
    appBar: AppBar(
      title: Text('${widget.title} · ${widget.photos.length} 张'),
      actions: [
        TextButton.icon(
          onPressed: _working ? null : () => unawaited(_openVlog()),
          icon: Icon(
            _working
                ? LucideIcons.hourglass
                : _vlog == null
                ? LucideIcons.clapperboard
                : LucideIcons.circlePlay,
            size: 20,
          ),
          label: Text(
            _vlog != null
                ? '播放 Vlog'
                : _pending
                ? '继续生成'
                : '生成 Vlog',
          ),
        ),
      ],
    ),
    body: Column(
      children: [
        if (_progress != null)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                const Icon(LucideIcons.hourglass, size: 18),
                const SizedBox(width: 12),
                Expanded(child: Text(_progress!)),
              ],
            ),
          ),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.all(2),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 2, crossAxisSpacing: 2),
            itemCount: widget.photos.length,
            itemBuilder: (context, index) {
              final entry = widget.photos[index];
              return InkWell(
                onTap: () => openGalleryPhoto(context, widget.photos, entry),
                child: LayoutBuilder(
                  builder: (context, constraints) => galleryThumbnail(context, entry, constraints.maxWidth),
                ),
              );
            },
          ),
        ),
      ],
    ),
  );
}

class _VlogPlayerPage extends StatefulWidget {
  final File video;
  final String title;

  const new({required this.video, required this.title});

  @override
  State<_VlogPlayerPage> createState() => _VlogPlayerPageState();
}

class _VlogPlayerPageState extends State<_VlogPlayerPage> {
  late final VideoPlayerController _controller = VideoPlayerController.file(widget.video);
  late final Future<void> _ready = _controller.initialize().then((_) => _controller.play());

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AvesScaffold(
    appBar: AppBar(title: Text(widget.title)),
    body: Center(
      child: FutureBuilder<void>(
        future: _ready,
        builder: (context, snapshot) {
          if (snapshot.hasError) return const Text('视频播放失败，请稍后重试');
          if (snapshot.connectionState != ConnectionState.done) return const CircularProgressIndicator();
          return ValueListenableBuilder<VideoPlayerValue>(
            valueListenable: _controller,
            builder: (context, value, _) => GestureDetector(
              onTap: () => value.isPlaying ? _controller.pause() : _controller.play(),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  AspectRatio(aspectRatio: value.aspectRatio, child: VideoPlayer(_controller)),
                  if (!value.isPlaying) const Icon(LucideIcons.circlePlay, size: 64, color: Colors.white),
                ],
              ),
            ),
          );
        },
      ),
    ),
  );
}

class _FilterPhotos extends StatefulWidget {
  const new();
  @override
  State<_FilterPhotos> createState() => _FilterPhotosState();
}

class _FilterPhotosState extends State<_FilterPhotos> {
  String _people = '', _place = '', _tag = '';
  bool _busy = false;
  String? _message;
  List<AvesEntry> _hits = [];

  Future<void> _search() async {
    if (_busy) return;
    final names = _people.split(RegExp('[,，、]')).map((s) => s.trim()).where((s) => s.isNotEmpty).toSet();
    if (names.isEmpty && _place.trim().isEmpty && _tag.trim().isEmpty) {
      setState(() {
        _hits = [];
        _message = '请输入至少一个筛选条件';
      });
      return;
    }
    setState(() {
      _busy = true;
      _hits = [];
      _message = null;
    });
    try {
      final source = context.gallery;
      final results = await NeugPhotoSearchRepository(source, resolvePersonPlaces: false).searchPhotos(people: names.toList(), city: _place.trim(), tag: _tag.trim());
      final visible = {for (final photo in source.visibleEntries) photo.id: photo};
      if (!mounted) return;
      setState(() {
        _hits = [
          for (final group in results.groups)
            for (final match in group.photos)
              if (visible[match.id] case final AvesEntry photo) photo,
        ];
        _message = '找到 ${_hits.length} 张照片';
      });
    } catch (_) {
      if (mounted) setState(() => _message = '查询失败，请刷新相册后重试。');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('筛选照片')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: [
          TextField(
            key: const ValueKey('filter-people'),
            decoration: const InputDecoration(labelText: '人物', helperText: '用逗号分隔多个姓名，只找同时出现的照片。'),
            onChanged: (value) => _people = value,
          ),
          TextField(
            decoration: const InputDecoration(labelText: '拍摄地点', helperText: '缺少地址时，可能需要联网将坐标转换为地名。'),
            onChanged: (value) => _place = value,
          ),
          TextField(
            decoration: const InputDecoration(labelText: '标签'),
            onChanged: (value) => _tag = value,
            onSubmitted: (_) => _search(),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _busy
                ? null
                : () {
                    FocusScope.of(context).unfocus();
                    unawaited(_search());
                  },
            child: Text(_busy ? '正在查找…' : '查找照片'),
          ),
          if (_message != null) Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text(_message!)),
          GridView.builder(
            physics: const NeverScrollableScrollPhysics(),
            shrinkWrap: true,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, crossAxisSpacing: 4, mainAxisSpacing: 4),
            itemCount: _hits.length,
            itemBuilder: (context, index) => InkWell(onTap: () => openGalleryPhoto(context, _hits, _hits[index]), child: galleryThumbnail(context, _hits[index], 128)),
          ),
        ],
      ),
    ),
  );
}
