import 'package:aves/model/entry/entry.dart';
import 'package:aves/widgets/common/basic/scaffold.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

class CaptionSearchPage extends StatefulWidget {
  final Future<List<({AvesEntry photo, String caption})>> Function(String) search;
  final Widget Function(BuildContext, AvesEntry) thumbnail;
  final void Function(BuildContext, List<AvesEntry>, AvesEntry) openPhoto;

  const new({super.key, required this.search, required this.thumbnail, required this.openPhoto});

  @override
  State<CaptionSearchPage> createState() => _CaptionSearchPageState();
}

class _CaptionSearchPageState extends State<CaptionSearchPage> {
  String _input = '';
  Future<List<({AvesEntry photo, String caption})>>? _results;

  void _search() {
    if (_input.trim().isEmpty) return;
    FocusScope.of(context).unfocus();
    final results = widget.search(_input);
    // 查询可能在下一帧之前失败。结果页仍从原 Future 读取错误。
    results.ignore();
    setState(() {
      _results = results;
    });
  }

  @override
  Widget build(BuildContext context) => AvesScaffold(
    appBar: AppBar(title: const Text('搜索照片描述')),
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: TextField(
            autofocus: true,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              labelText: '描述中的关键词',
              suffixIcon: IconButton(tooltip: '搜索', icon: const Icon(LucideIcons.search), onPressed: _search),
            ),
            onChanged: (text) {
              _input = text;
              if (_results != null) setState(() => _results = null);
            },
            onSubmitted: (_) => _search(),
          ),
        ),
        if (_results != null)
          Expanded(
            child: FutureBuilder(
              future: _results,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
                if (snapshot.hasError) {
                  return const Center(child: Text('搜索照片描述失败，请重试。'));
                }
                final hits = snapshot.requireData;
                if (hits.isEmpty) return const Center(child: Text('没有找到描述匹配的照片'));
                return ListView.builder(
                  itemCount: hits.length,
                  itemBuilder: (context, index) {
                    final hit = hits[index];
                    return ListTile(
                      leading: SizedBox.square(
                        dimension: 56,
                        child: widget.thumbnail(context, hit.photo),
                      ),
                      title: Text(hit.caption),
                      onTap: () => widget.openPhoto(context, [for (final item in hits) item.photo], hit.photo),
                    );
                  },
                );
              },
            ),
          ),
      ],
    ),
  );
}
