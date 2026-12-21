import 'razorpay_checkout.dart';

/// Non-web / test fallback when Razorpay JS Checkout is unavailable.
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
  return RazorpayCheckoutResult.failed(
    'Razorpay Web Checkout is available in the browser deployment. Open Aura Stream in Chrome/Web to complete payment.',
  );
}
