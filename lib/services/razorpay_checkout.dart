/// Conditional export wrapper for Razorpay Checkout JS interop.
export 'razorpay_checkout_stub.dart'
    if (dart.library.js_interop) 'razorpay_checkout_web.dart';

/// Platform-agnostic Razorpay Checkout result.
class RazorpayCheckoutResult {
  final bool success;
  final bool cancelled;
  final String? orderId;
  final String? paymentId;
  final String? signature;
  final String? errorMessage;

  const RazorpayCheckoutResult({
    required this.success,
    this.cancelled = false,
    this.orderId,
    this.paymentId,
    this.signature,
    this.errorMessage,
  });

  factory RazorpayCheckoutResult.cancelled() =>
      const RazorpayCheckoutResult(success: false, cancelled: true);

  factory RazorpayCheckoutResult.failed(String message) =>
      RazorpayCheckoutResult(success: false, errorMessage: message);
}
