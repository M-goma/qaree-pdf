# الماسح الضوئي من Google: لا تحذف أو تغيّر أسماء هذه الأجزاء عند تصغير التطبيق
-keep class com.google.mlkit.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_document_scanner.** { *; }
-keep class com.google.android.gms.common.moduleinstall.** { *; }
-keep class com.google.android.gms.common.api.** { *; }
-keep class com.google.android.gms.tasks.** { *; }
-keep class com.qareepdf.qaree_pdf.** { *; }
-dontwarn com.google.mlkit.**
-keep class com.dexterous.** { *; }
