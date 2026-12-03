import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../platform/env.dart';
import '../platform/fs.dart';
import '../ui/file_actions.dart';

/// عارض بسيط لملفات Markdown وLaTeX والنص
class TextViewerScreen extends StatefulWidget {
  const TextViewerScreen({super.key, required this.path, required this.name});
  final String path, name;
  @override
  State<TextViewerScreen> createState() => _TextViewerScreenState();
}

class _TextViewerScreenState extends State<TextViewerScreen> {
  String? _text;

  @override
  void initState() {
    super.initState();
    prefs.touchRecent(widget.path, widget.name, 1);
    Fs.read(widget.path).then((b) {
      if (mounted) setState(() => _text = utf8.decode(b, allowMalformed: true));
    }).catchError((_) {
      if (mounted) setState(() => _text = 'تعذّر قراءة الملف');
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = _text;
    final code = widget.name.toLowerCase().endsWith('.tex');
    final rtl = t != null && RegExp(r'[؀-ۿ]').hasMatch(t);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: 'نسخ الكل',
            icon: const Icon(Icons.copy_all),
            onPressed: t == null
                ? null
                : () {
                    Clipboard.setData(ClipboardData(text: t));
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم نسخ النص')));
                  },
          ),
          IconButton(
            tooltip: isComputer ? FileActions.saveLabel : 'مشاركة',
            icon: Icon(isComputer ? Icons.save_alt : Icons.share),
            onPressed: () => showShareSheet(context, widget.path, widget.name),
          ),
        ],
      ),
      body: t == null
          ? const Center(child: CircularProgressIndicator())
          : SelectionArea(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Text(
                    t,
                    textDirection: code ? TextDirection.ltr : (rtl ? TextDirection.rtl : TextDirection.ltr),
                    style: TextStyle(
                      height: 1.8,
                      fontSize: code ? 13 : 15,
                      fontFamilyFallback: const ['NotoSansArabic'],
                      fontFamily: code ? 'monospace' : null,
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}
