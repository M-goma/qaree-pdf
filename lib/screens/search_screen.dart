import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../services/doc_kind.dart';
import '../services/file_search.dart';
import '../ui/file_actions.dart';
import 'viewer_screen.dart';

/// البحث داخل محتوى كل الملفات (PDF ووورد وإكسل وباوربوينت والنصوص)
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key, this.initial = ''});
  final String initial;
  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  late final _c = TextEditingController(text: widget.initial);
  String _status = '';
  bool _indexing = true;
  List<SearchHit> _hits = [];
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    FileSearch.refresh(onProgress: (d, t, n) {
      if (mounted) setState(() => _status = 'جارٍ تجهيز ملفاتك للبحث (${d + 1} من $t): $n');
    }).whenComplete(() {
      if (!mounted) return;
      setState(() {
        _indexing = false;
        _status = '';
      });
      _run();
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _c.dispose();
    super.dispose();
  }

  void _onChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), _run);
  }

  Future<void> _run() async {
    final h = await FileSearch.search(_c.text);
    if (mounted) setState(() => _hits = h);
  }

  void _open(SearchHit h) {
    if (DocKind.of(h.name) == DocKind.pdf) {
      Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => ViewerScreen(
            path: h.path, name: h.name, startPage: h.part <= 0 ? null : h.part, searchFor: h.part < 0 ? null : _c.text),
      ));
    } else {
      FileActions.open(context, h.path, h.name);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // نجمع النتائج حسب الملف
    final groups = <String, List<SearchHit>>{};
    for (final h in _hits) {
      groups.putIfAbsent(h.path, () => []).add(h);
    }
    final q = _c.text.trim();
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _c,
          autofocus: true,
          onChanged: _onChanged,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => _run(),
          decoration: const InputDecoration(hintText: 'ابحث داخل كل ملفاتك...', border: InputBorder.none),
        ),
        actions: [
          if (q.isNotEmpty)
            IconButton(
              tooltip: 'مسح',
              icon: const Icon(Icons.close),
              onPressed: () {
                _c.clear();
                _run();
              },
            ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(padding: const EdgeInsets.all(14), children: [
            if (_indexing) ...[
              const LinearProgressIndicator(),
              const SizedBox(height: 8),
              Text(_status, style: TextStyle(color: scheme.outline, fontSize: 12)),
              const SizedBox(height: 8),
            ],
            if (!_indexing && q.length >= 2 && groups.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 40),
                child: Text('لا توجد نتائج لـ «$q» في أسماء الملفات ولا داخلها.\nالملفات الممسوحة ضوئيًا (صور) لا يمكن البحث داخل نصها.',
                    textAlign: TextAlign.center, style: TextStyle(color: scheme.outline, height: 1.8)),
              ),
            if (q.length < 2 && !_indexing)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 40),
                child: Column(children: [
                  Icon(Icons.manage_search, size: 64, color: scheme.primary),
                  const SizedBox(height: 10),
                  Text('اكتب اسم موظف، أو رقم عقد، أو أي كلمة',
                      textAlign: TextAlign.center, style: TextStyle(color: scheme.outline)),
                  const SizedBox(height: 4),
                  Text('يبحث داخل PDF ووورد وإكسل وباوربوينت، ولا يهتم بالهمزات والتشكيل',
                      textAlign: TextAlign.center, style: TextStyle(color: scheme.outline, fontSize: 12)),
                ]),
              ),
            if (groups.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text('${_hits.length} نتيجة في ${groups.length} ${groups.length == 1 ? 'ملف' : 'ملفات'}',
                    style: TextStyle(color: scheme.outline, fontSize: 12)),
              ),
            for (final g in groups.entries)
              Card(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      Container(
                        width: 34,
                        height: 34,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: DocKind.of(g.value.first.name).color, borderRadius: BorderRadius.circular(8)),
                        child: Text(DocKind.badgeOf(g.value.first.name),
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 10)),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(g.value.first.name,
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ]),
                    for (final h in g.value)
                      InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => _open(h),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            if (h.part != 0)
                              Container(
                                margin: const EdgeInsetsDirectional.only(end: 8, top: 2),
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(color: scheme.secondaryContainer, borderRadius: BorderRadius.circular(8)),
                                child: Text(
                                    h.part < 0 ? 'الاسم' : '${DocKind.of(h.name) == DocKind.pptx ? 'شريحة' : 'ص'} ${h.part}',
                                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                              ),
                            Expanded(
                              child: Text.rich(
                                TextSpan(style: const TextStyle(height: 1.7, fontSize: 13), children: [
                                  TextSpan(text: h.snippet.substring(0, h.start.clamp(0, h.snippet.length))),
                                  TextSpan(
                                    text: h.snippet.substring(
                                        h.start.clamp(0, h.snippet.length), (h.start + h.length).clamp(0, h.snippet.length)),
                                    style: TextStyle(backgroundColor: const Color(0xFFFFEB3B).withValues(alpha: .7), fontWeight: FontWeight.w800),
                                  ),
                                  TextSpan(text: h.snippet.substring((h.start + h.length).clamp(0, h.snippet.length))),
                                ]),
                              ),
                            ),
                          ]),
                        ),
                      ),
                  ]),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}
