import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

import 'prefs.dart';

/// معرّف المنتج — يجب أن يطابق تمامًا ما تنشئه في Google Play Console
/// (تحقيق الدخل ← المنتجات ← المنتجات داخل التطبيق)
const String kProProductId = 'pro_lifetime';

/// يدير الشراء لمرة واحدة (Non-consumable) لفتح النسخة الكاملة مدى الحياة
class PurchaseService extends ChangeNotifier {
  PurchaseService(this._prefs);

  final AppPrefs _prefs;
  late final InAppPurchase _iap = InAppPurchase.instance;
  StreamSubscription<List<PurchaseDetails>>? _sub;

  bool available = false;
  bool busy = false;
  ProductDetails? product;
  String? lastError;

  /// السعر كما يعرضه جوجل بعملة المستخدم (مثلًا: EGP 100.00)
  String get priceLabel => product?.price ?? '100 ج.م';

  Future<void> init() async {
    _sub = _iap.purchaseStream.listen(
      _onPurchases,
      onError: (Object e) {
        lastError = e.toString();
        busy = false;
        notifyListeners();
      },
    );

    available = await _iap.isAvailable();
    if (!available) {
      notifyListeners();
      return;
    }

    final resp = await _iap.queryProductDetails({kProProductId});
    if (resp.productDetails.isNotEmpty) {
      product = resp.productDetails.first;
    }
    notifyListeners();

    // مزامنة صامتة: تعيد تفعيل النسخة الكاملة لو أعاد المستخدم تثبيت التطبيق
    await _iap.restorePurchases();
  }

  Future<void> buy() async {
    lastError = null;
    if (!available || product == null) {
      lastError =
          'المتجر غير متاح الآن. تأكد من الاتصال بالإنترنت وحساب Google Play.';
      notifyListeners();
      return;
    }
    busy = true;
    notifyListeners();
    await _iap.buyNonConsumable(
      purchaseParam: PurchaseParam(productDetails: product!),
    );
  }

  Future<void> restore() async {
    lastError = null;
    busy = true;
    notifyListeners();
    await _iap.restorePurchases();
    // إن لم يوجد شراء سابق فلن يصل أي حدث، لذلك نوقف المؤشر بعد مهلة قصيرة
    Future.delayed(const Duration(seconds: 4), () {
      if (busy) {
        busy = false;
        notifyListeners();
      }
    });
  }

  Future<void> _onPurchases(List<PurchaseDetails> list) async {
    for (final p in list) {
      if (p.productID != kProProductId) continue;
      switch (p.status) {
        case PurchaseStatus.pending:
          busy = true;
          break;
        case PurchaseStatus.purchased:
        case PurchaseStatus.restored:
          await _prefs.setPro(true);
          busy = false;
          break;
        case PurchaseStatus.error:
          lastError = p.error?.message ?? 'تعذّر إتمام الشراء';
          busy = false;
          break;
        case PurchaseStatus.canceled:
          busy = false;
          break;
      }
      // مهم جدًا: تأكيد الشراء، وإلا يُلغيه جوجل ويسترد المبلغ بعد 3 أيام
      if (p.pendingCompletePurchase) {
        await _iap.completePurchase(p);
      }
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}
