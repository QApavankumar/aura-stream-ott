import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'razorpay_checkout.dart';

/// Wasm-safe `dart:js_interop` wrapper around Razorpay Standard Web Checkout.
/// Uses `callAsConstructor` so it compiles on Dart SDK constraints < 3.3 without `extension type`.
Future<RazorpayCheckoutResult> openRazorpayCheckout({
  required String keyId,
  required String orderId,
  required int amountPaise,
  required String currency,
  required String title,
  required String description,
  String? prefillName,
  String? prefillEmail,
}) async {
  if (!globalContext.has('Razorpay')) {
    return RazorpayCheckoutResult.failed(
      'Razorpay Checkout script failed to load. Check your internet connection and reload the page.',
    );
  }

  final completer = Completer<RazorpayCheckoutResult>();

  void completeOnce(RazorpayCheckoutResult result) {
    if (!completer.isCompleted) {
      completer.complete(result);
    }
  }

  try {
    final options = JSObject();
    options.setProperty('key'.toJS, keyId.toJS);
    options.setProperty('amount'.toJS, amountPaise.toJS);
    options.setProperty('currency'.toJS, currency.toJS);
    options.setProperty('name'.toJS, title.toJS);
    options.setProperty('description'.toJS, description.toJS);
    options.setProperty('order_id'.toJS, orderId.toJS);

    final prefill = JSObject();
    if (prefillName != null && prefillName.trim().isNotEmpty) {
      prefill.setProperty('name'.toJS, prefillName.trim().toJS);
    }
    if (prefillEmail != null && prefillEmail.trim().isNotEmpty) {
      prefill.setProperty('email'.toJS, prefillEmail.trim().toJS);
    }
    options.setProperty('prefill'.toJS, prefill);

    final theme = JSObject();
    theme.setProperty('color'.toJS, '#F59E0B'.toJS);
    options.setProperty('theme'.toJS, theme);

    final handler = ((JSObject response) {
      final rzOrderId = response.getProperty('razorpay_order_id'.toJS);
      final rzPaymentId = response.getProperty('razorpay_payment_id'.toJS);
      final rzSignature = response.getProperty('razorpay_signature'.toJS);
      completeOnce(
        RazorpayCheckoutResult(
          success: true,
          orderId: rzOrderId != null ? rzOrderId.dartify()?.toString() : orderId,
          paymentId: rzPaymentId != null ? rzPaymentId.dartify()?.toString() : null,
          signature: rzSignature != null ? rzSignature.dartify()?.toString() : null,
        ),
      );
    }).toJS;
    options.setProperty('handler'.toJS, handler);

    final modal = JSObject();
    final onDismiss = (() {
      completeOnce(RazorpayCheckoutResult.cancelled());
    }).toJS;
    modal.setProperty('ondismiss'.toJS, onDismiss);
    options.setProperty('modal'.toJS, modal);

    final ctor = globalContext.getProperty('Razorpay'.toJS);
    if (ctor == null || !ctor.typeofEquals('function')) {
      return RazorpayCheckoutResult.failed(
        'Razorpay Checkout constructor is unavailable. Please reload and try again.',
      );
    }
    final client = (ctor as JSFunction).callAsConstructor<JSObject>(options);
    client.callMethod('open'.toJS);
  } catch (e) {
    completeOnce(
      RazorpayCheckoutResult.failed('Could not launch Razorpay Checkout: $e'),
    );
  }

  return completer.future;
}
