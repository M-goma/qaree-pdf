# قارئ PDF - بلا إعلانات

تطبيق أندرويد عربي لقراءة ملفات PDF، مبني بـ Flutter.

- **مجانًا:** فتح الملفات، والفتح من واتساب والبريد، وتذكّر آخر صفحة، وآخر 5 ملفات.
- **النسخة الكاملة (شراء لمرة واحدة `pro_lifetime`):** البحث، والوضع الليلي، والعلامات المرجعية، وسجل غير محدود.

**سياسة الخصوصية:** https://m-goma.github.io/qaree-pdf/privacy.html

## البناء
```bash
flutter pub get
flutter build appbundle --release --target-platform android-arm,android-arm64 --obfuscate --split-debug-info=build/symbols
```
يحتاج التوقيع إلى `keys/upload-keystore.jks` و`android/key.properties`، وهما **غير مرفوعين هنا عمدًا** (احتفظ بهما في نسخة احتياطية خاصة).

دليل النشر خطوة بخطوة: [دليل_النشر.md](دليل_النشر.md)
