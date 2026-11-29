import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../services/local_library.dart';
import '../services/pdf_tools.dart';
import 'viewer_screen.dart';

/// دمج عدة ملفات PDF في ملف واحد بالترتيب الذي تختاره
class MergeScreen extends StatefulWidget {
  const MergeScreen({super.key, this.initial = const []});
  final List<(String, String)> initial; // (المسار، الاسم)

  @override
  State<MergeScreen> createState() => _MergeScreenState();
}

class _MergeScreenState extends State<MergeScreen> {
  late final List<(String, String)> _files = [...widget.initial];
  bool _busy = false;

  Future<void> _add() async {
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf'],
    );
    for (final f in picked) {
      final path = f.path;
      if (path == null) continue;
      final saved = await LocalLibrary.import(path, f.name);
      if (!mounted) return;
      setState(() => _files.add((saved, f.name)));
    }
  }

  Future<void> _merge() async {
    setState(() => _busy = true);
    try {
      final (path, name) = await PdfTools.merge(
        _files.map((f) => f.$1).toList(),
      );
      await prefs.touchRecent(path, name, 1);
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => ViewerScreen(path: path, name: name),
        ),
      );
    } on PdfToolException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('دمج ملفات PDF')),
      body: _busy
          ? const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 16),
                  Text('جارٍ دمج الملفات...'),
                ],
              ),
            )
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    _files.isEmpty
                        ? 'أضف ملفين أو أكثر، ثم رتّبهم بالسحب.'
                        : 'اسحب ☰ لتغيير الترتيب. الملف الأول يكون في البداية.',
                    style: TextStyle(color: scheme.outline),
                  ),
                ),
                Expanded(
                  child: ReorderableListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    itemCount: _files.length,
                    onReorderItem: (a, b) => setState(() {
                      _files.insert(b, _files.removeAt(a));
                    }),
                    itemBuilder: (context, i) {
                      final f = _files[i];
                      return Card(
                        key: ValueKey('${f.$1}#$i'),
                        child: ListTile(
                          leading: CircleAvatar(child: Text('${i + 1}')),
                          title: Text(
                            f.$2,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: 'إزالة',
                                icon: const Icon(Icons.close),
                                onPressed: () =>
                                    setState(() => _files.removeAt(i)),
                              ),
                              ReorderableDragStartListener(
                                index: i,
                                child: const Icon(Icons.drag_handle),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size.fromHeight(52),
                            ),
                            onPressed: _add,
                            icon: const Icon(Icons.add),
                            label: const Text('إضافة ملفات'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(52),
                            ),
                            onPressed: _files.length < 2 ? null : _merge,
                            icon: const Icon(Icons.merge_type),
                            label: Text('دمج (${_files.length})'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
