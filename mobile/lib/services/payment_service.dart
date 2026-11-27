import 'dart:convert';
import 'dart:math';

import '../core/api_client.dart';

/// ============================================================================
/// SMARTTRIP ETHIOPIA
/// Production-Oriented Payment Service
///
/// Architecture:
///   Flutter -> ApiClient -> FastAPI -> Ethiopian Gateway (Telebirr / CBE Birr / Amole / Bank)
/// ============================================================================

/// ---------------------------------------------------------------------------
/// PAYMENT PROVIDERS / METHODS
/// ---------------------------------------------------------------------------

enum PaymentProvider {
  chapa,
  telebirr,
  cbeBirr,
  amole,
  card,
  bankTransfer,
  other,
}

extension PaymentProviderExtension on PaymentProvider {
  String get apiValue {
    switch (this) {
      case PaymentProvider.chapa:
        return 'chapa';
      case PaymentProvider.telebirr:
        return 'telebirr';
      case PaymentProvider.cbeBirr:
        return 'cbe_birr';
      case PaymentProvider.amole:
        return 'amole';
      case PaymentProvider.card:
        return 'card';
      case PaymentProvider.bankTransfer:
        return 'bank_transfer';
      case PaymentProvider.other:
        return 'other';
    }
  }

  String get displayName {
    switch (this) {
      case PaymentProvider.chapa:
        return 'Chapa';
      case PaymentProvider.telebirr:
        return 'Telebirr';
      case PaymentProvider.cbeBirr:
        return 'CBE Birr';
      case PaymentProvider.amole:
        return 'Amole';
      case PaymentProvider.card:
        return 'Card';
      case PaymentProvider.bankTransfer:
        return 'Bank / Other Methods';
      case PaymentProvider.other:
        return 'Other';
    }
  }

  static PaymentProvider fromApi(String? value) {
    switch (value?.trim().toLowerCase()) {
      case 'chapa':
        return PaymentProvider.chapa;
      case 'telebirr':
        return PaymentProvider.telebirr;
      case 'cbe_birr':
      case 'cbe-birr':
      case 'cbebirr':
        return PaymentProvider.cbeBirr;
      case 'amole':
        return PaymentProvider.amole;
      case 'card':
      case 'bank_card':
      case 'bank-card':
      case 'bankcard':
        return PaymentProvider.card;
      case 'bank_transfer':
      case 'bank-transfer':
      case 'bank':
        return PaymentProvider.bankTransfer;
      default:
        return PaymentProvider.other;
    }
  }
}

/// ---------------------------------------------------------------------------
/// PAYMENT STATUS
/// ---------------------------------------------------------------------------

enum PaymentStatus {
  initialized,
  pending,
  processing,
  successful,
  failed,
  cancelled,
  expired,
  refunded,
  partiallyRefunded,
  unknown,
}

extension PaymentStatusExtension on PaymentStatus {
  bool get isSuccessful => this == PaymentStatus.successful;

  bool get isPending =>
      this == PaymentStatus.initialized ||
      this == PaymentStatus.pending ||
      this == PaymentStatus.processing;

  bool get isTerminal =>
      this == PaymentStatus.successful ||
      this == PaymentStatus.failed ||
      this == PaymentStatus.cancelled ||
      this == PaymentStatus.expired ||
      this == PaymentStatus.refunded;

  String get displayName {
    switch (this) {
      case PaymentStatus.initialized:
        return 'Initialized';
      case PaymentStatus.pending:
        return 'Pending';
      case PaymentStatus.processing:
        return 'Processing';
      case PaymentStatus.successful:
        return 'Successful';
      case PaymentStatus.failed:
        return 'Failed';
      case PaymentStatus.cancelled:
        return 'Cancelled';
      case PaymentStatus.expired:
        return 'Expired';
      case PaymentStatus.refunded:
        return 'Refunded';
      case PaymentStatus.partiallyRefunded:
        return 'Partially Refunded';
      case PaymentStatus.unknown:
        return 'Unknown';
    }
  }

  static PaymentStatus fromApi(String? value) {
    switch (value?.trim().toLowerCase()) {
      case 'initialized':
      case 'created':
        return PaymentStatus.initialized;
      case 'pending':
      case 'pending_payment':
      case 'awaiting_payment':
      case 'awaiting-payment':
        return PaymentStatus.pending;
      case 'processing':
      case 'in_progress':
        return PaymentStatus.processing;
      case 'success':
      case 'successful':
      case 'paid':
      case 'completed':
      case 'confirmed':
        return PaymentStatus.successful;
      case 'failed':
      case 'failure':
        return PaymentStatus.failed;
      case 'cancelled':
      case 'canceled':
        return PaymentStatus.cancelled;
      case 'expired':
        return PaymentStatus.expired;
      case 'refunded':
        return PaymentStatus.refunded;
      case 'partially_refunded':
      case 'partial_refund':
        return PaymentStatus.partiallyRefunded;
      default:
        return PaymentStatus.unknown;
    }
  }
}

/// ---------------------------------------------------------------------------
/// PAYMENT EXCEPTION
/// ---------------------------------------------------------------------------

class PaymentServiceException implements Exception {
  const PaymentServiceException({
    required this.message,
    this.code,
    this.statusCode,
    this.cause,
  });

  final String message;
  final String? code;
  final int? statusCode;
  final Object? cause;

  bool get isUnauthorized => statusCode == 401;
  bool get isForbidden => statusCode == 403;
  bool get isNotFound => statusCode == 404;
  bool get isConflict => statusCode == 409;
  bool get isValidationError => statusCode == 422;
  bool get isServerError => statusCode != null && statusCode! >= 500;

  @override
  String toString() {
    return 'PaymentServiceException: $message'
        '${statusCode == null ? '' : ' (HTTP $statusCode)'}';
  }
}

/// ---------------------------------------------------------------------------
/// PAYMENT API ROUTES (Matches FastAPI /api/v1/payments/*)
/// ---------------------------------------------------------------------------

class PaymentApiRoutes {
  const PaymentApiRoutes({
    this.initiate = '/payments/initiate',
    this.details = '/payments',
    this.verify = '/payments/verify',
    this.cancel = '/payments',
  });

  final String initiate;
  final String details;
  final String verify;
  final String cancel;

  String paymentDetails(String paymentId) {
    return '$details/${Uri.encodeComponent(paymentId)}';
  }

  String paymentVerify(String txRef) {
    return '$verify/${Uri.encodeComponent(txRef)}';
  }

  String paymentCancel(String paymentId) {
    return '$cancel/${Uri.encodeComponent(paymentId)}/cancel';
  }
}

/// ---------------------------------------------------------------------------
/// PAYMENT INITIALIZATION REQUEST
/// ---------------------------------------------------------------------------

class PaymentInitializationRequest {
  const PaymentInitializationRequest({
    required this.bookingId,
    required this.provider,
    required this.idempotencyKey,
    this.returnUrl,
    this.bankCode,
    this.bankName,
    this.phoneNumber,
  });

  final String bookingId;
  final PaymentProvider provider;
  final String idempotencyKey;
  final String? returnUrl;
  final String? bankCode;
  final String? bankName;
  final String? phoneNumber;

  Map<String, dynamic> toJson() {
    final String normalizedBookingId = bookingId.trim();
    final Map<String, dynamic> result = <String, dynamic>{
      'booking_id': normalizedBookingId,
      'payment_method': provider.apiValue,
      'provider': provider.apiValue,
      'idempotency_key': idempotencyKey.trim(),
    };

    if (returnUrl != null && returnUrl!.trim().isNotEmpty) {
      result['return_url'] = returnUrl!.trim();
    }
    if (bankCode != null && bankCode!.trim().isNotEmpty) {
      result['bank_code'] = bankCode!.trim();
    }
    if (bankName != null && bankName!.trim().isNotEmpty) {
      result['bank_name'] = bankName!.trim();
    }
    if (phoneNumber != null && phoneNumber!.trim().isNotEmpty) {
      result['phone_number'] = phoneNumber!.trim();
    }

    return result;
  }

  void validate() {
    final String trimmedBookingId = bookingId.trim();
    if (trimmedBookingId.isEmpty) {
      throw const PaymentServiceException(
        message: 'Booking ID is required.',
        code: 'INVALID_BOOKING_ID',
      );
    }

    final RegExp uuidPattern = RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
    );
    if (!uuidPattern.hasMatch(trimmedBookingId)) {
      throw const PaymentServiceException(
        message: 'Booking ID must be a valid UUID.',
        code: 'INVALID_BOOKING_UUID',
      );
    }

    if (idempotencyKey.trim().length < 8) {
      throw const PaymentServiceException(
        message: 'A valid idempotency key is required.',
        code: 'INVALID_IDEMPOTENCY_KEY',
      );
    }

    if (returnUrl != null && returnUrl!.trim().isNotEmpty) {
      PaymentService.validateCheckoutUrl(returnUrl!);
    }
  }
}

/// ---------------------------------------------------------------------------
/// PAYMENT TRANSACTION MODEL
/// ---------------------------------------------------------------------------

class PaymentTransaction {
  const PaymentTransaction({
    required this.id,
    required this.bookingId,
    required this.provider,
    required this.status,
    required this.amount,
    required this.currency,
    this.transactionReference,
    this.checkoutUrl,
    this.createdAt,
    this.updatedAt,
    this.expiresAt,
    this.failureReason,
  });

  final String id;
  final String bookingId;
  final PaymentProvider provider;
  final PaymentStatus status;
  final double amount;
  final String currency;

  final String? transactionReference;
  final String? checkoutUrl;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final DateTime? expiresAt;
  final String? failureReason;

  bool get isSuccessful => status.isSuccessful;
  bool get isPending => status.isPending;
  bool get canOpenCheckout =>
      checkoutUrl != null && checkoutUrl!.isNotEmpty && status.isPending;

  factory PaymentTransaction.fromJson(
    Map<String, dynamic> json, {
    String? fallbackBookingId,
    String? fallbackId,
    String? fallbackTxRef,
  }) {
    final String? txRef =
        _paymentOptionalString(
          json['tx_ref'] ?? json['transaction_reference'] ?? json['reference'],
        ) ??
        fallbackTxRef;

    final String id =
        _paymentOptionalString(json['id'] ?? json['payment_id']) ??
        txRef ??
        fallbackId ??
        '';

    final String bookingId =
        _paymentOptionalString(json['booking_id'] ?? json['bookingId']) ??
        fallbackBookingId ??
        '';

    if (id.isEmpty) {
      throw const FormatException(
        'Payment response is missing payment ID or tx_ref.',
      );
    }

    final String? rawCheckoutUrl = _paymentOptionalString(
      json['checkout_url'] ?? json['payment_url'] ?? json['checkoutUrl'],
    );

    if (rawCheckoutUrl != null) {
      PaymentService.validateCheckoutUrl(rawCheckoutUrl);
    }

    final dynamic rawAmount =
        json['amount'] ??
        json['total_amount'] ??
        json['paid_amount'] ??
        json['estimated_total'];

    final String rawProvider = _paymentString(
      json['payment_method'] ?? json['provider'] ?? json['channel'],
    );

    final String rawStatus = _paymentString(
      json['status'] ?? json['payment_status'] ?? json['booking_status'],
    );

    return PaymentTransaction(
      id: id,
      bookingId: bookingId,
      provider: PaymentProviderExtension.fromApi(rawProvider),
      status: PaymentStatusExtension.fromApi(rawStatus),
      amount: _paymentDouble(rawAmount),
      currency: _paymentString(json['currency']).isEmpty
          ? 'ETB'
          : _paymentString(json['currency']).toUpperCase(),
      transactionReference: txRef,
      checkoutUrl: rawCheckoutUrl,
      createdAt: _paymentDate(json['created_at']),
      updatedAt: _paymentDate(json['updated_at']),
      expiresAt: _paymentDate(json['expires_at']),
      failureReason: _paymentOptionalString(
        json['failure_reason'] ?? json['failure_message'] ?? json['message'],
      ),
    );
  }
}

/// ---------------------------------------------------------------------------
/// PAYMENT SERVICE
/// ---------------------------------------------------------------------------

class PaymentService {
  PaymentService({
    required ApiClient apiClient,
    PaymentApiRoutes routes = const PaymentApiRoutes(),
    this.electronicPaymentsEnabled = true,
  }) : _apiClient = apiClient,
       _routes = routes;

  final ApiClient _apiClient;
  final PaymentApiRoutes _routes;
  final bool electronicPaymentsEnabled;

  static const String supportedCurrency = 'ETB';

  /// POST /api/v1/payments/initiate
  Future<PaymentTransaction> initializePayment({
    required String bookingId,
    required PaymentProvider provider,
    String? returnUrl,
    String? idempotencyKey,
    String? bankCode,
    String? bankName,
    String? phoneNumber,
  }) async {
    _ensurePaymentsEnabled();

    final PaymentInitializationRequest request = PaymentInitializationRequest(
      bookingId: bookingId,
      provider: provider,
      idempotencyKey: idempotencyKey ?? generateIdempotencyKey(),
      returnUrl: returnUrl,
      bankCode: bankCode,
      bankName: bankName,
      phoneNumber: phoneNumber,
    );

    request.validate();

    try {
      final dynamic response = await _apiClient.post<dynamic>(
        _routes.initiate,
        data: request.toJson(),
      );

      final PaymentTransaction transaction = PaymentTransaction.fromJson(
        _extractMap(response),
        fallbackBookingId: bookingId,
      );

      if (transaction.bookingId.isNotEmpty &&
          transaction.bookingId != bookingId) {
        throw const FormatException('Payment belongs to a different booking.');
      }

      if (transaction.currency != supportedCurrency) {
        throw const FormatException(
          'Unsupported payment currency returned by the server.',
        );
      }

      if (transaction.status == PaymentStatus.failed ||
          transaction.status == PaymentStatus.cancelled) {
        throw PaymentServiceException(
          message:
              transaction.failureReason ??
              'The payment session could not be initialized.',
          code: 'PAYMENT_INITIALIZATION_FAILED',
        );
      }

      return transaction;
    } catch (error) {
      throw _mapException(error);
    }
  }

  /// GET /api/v1/payments/{payment_id}
  Future<PaymentTransaction> getPaymentDetails(String paymentId) async {
    _ensurePaymentsEnabled();
    _validateId(paymentId, 'Payment ID');

    try {
      final dynamic response = await _apiClient.get<dynamic>(
        _routes.paymentDetails(paymentId),
      );

      return PaymentTransaction.fromJson(
        _extractMap(response),
        fallbackId: paymentId,
      );
    } catch (error) {
      throw _mapException(error);
    }
  }

  /// GET /api/v1/payments/verify/{tx_ref}
  Future<PaymentTransaction> verifyPayment({
    required String txRef,
    bool sandbox = false,
  }) async {
    _ensurePaymentsEnabled();
    _validateId(txRef, 'Transaction reference');

    try {
      final dynamic response = await _apiClient.get<dynamic>(
        _routes.paymentVerify(txRef),
        queryParameters: sandbox ? <String, dynamic>{'sandbox': true} : null,
      );

      return PaymentTransaction.fromJson(
        _extractMap(response),
        fallbackId: txRef,
        fallbackTxRef: txRef,
      );
    } catch (error) {
      throw _mapException(error);
    }
  }

  /// POST /api/v1/payments/{payment_id}/cancel
  Future<PaymentTransaction> cancelPayment({
    required String paymentId,
    String? reason,
  }) async {
    _ensurePaymentsEnabled();
    _validateId(paymentId, 'Payment ID');

    try {
      final Map<String, dynamic> payload = <String, dynamic>{};
      if (reason != null && reason.trim().isNotEmpty) {
        payload['reason'] = reason.trim();
      }

      final dynamic response = await _apiClient.post<dynamic>(
        _routes.paymentCancel(paymentId),
        data: payload,
      );

      return PaymentTransaction.fromJson(
        _extractMap(response),
        fallbackId: paymentId,
      );
    } catch (error) {
      throw _mapException(error);
    }
  }

  Future<PaymentStatus> getPaymentStatus(String paymentId) async {
    final PaymentTransaction transaction = await getPaymentDetails(paymentId);
    return transaction.status;
  }

  static String formatAmount(
    double amount, {
    String currency = supportedCurrency,
  }) {
    if (!amount.isFinite || amount < 0) {
      throw ArgumentError.value(
        amount,
        'amount',
        'Amount must be finite and non-negative.',
      );
    }
    return '$currency ${amount.toStringAsFixed(2)}';
  }

  /// Allows HTTPS in general, and HTTP for local/emulator development
  /// (localhost, 127.0.0.1, 10.0.2.2).
  static void validateCheckoutUrl(String value) {
    final Uri? uri = Uri.tryParse(value.trim());

    if (uri == null ||
        !uri.hasScheme ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      throw const PaymentServiceException(
        message: 'The payment checkout URL is invalid.',
        code: 'INVALID_CHECKOUT_URL',
      );
    }

    final bool isLocalOrEmulator =
        uri.host == 'localhost' ||
        uri.host == '127.0.0.1' ||
        uri.host == '10.0.2.2';

    final bool isSecureHttps = uri.scheme == 'https';
    final bool isAllowedDevHttp = uri.scheme == 'http' && isLocalOrEmulator;

    if (!isSecureHttps && !isAllowedDevHttp) {
      throw const PaymentServiceException(
        message: 'Payment checkout requires a secure HTTPS URL.',
        code: 'INSECURE_CHECKOUT_URL',
      );
    }
  }

  static String generateIdempotencyKey() {
    final Random random = Random.secure();
    final List<int> bytes = List<int>.generate(32, (_) => random.nextInt(256));
    return base64Url.encode(bytes).replaceAll('=', '');
  }

  Map<String, dynamic> _extractMap(dynamic response) {
    dynamic data = response;

    if (data is String) {
      data = jsonDecode(data);
    }

    if (data is! Map) {
      throw const FormatException(
        'Invalid payment response. Expected a JSON object.',
      );
    }

    final Map<String, dynamic> outer = Map<String, dynamic>.from(data);
    Map<String, dynamic> inner = outer;

    if (outer['data'] is Map) {
      inner = Map<String, dynamic>.from(outer['data'] as Map);
    } else if (outer['payment'] is Map) {
      inner = Map<String, dynamic>.from(outer['payment'] as Map);
    } else if (outer['transaction'] is Map) {
      inner = Map<String, dynamic>.from(outer['transaction'] as Map);
    }

    // Preserve top-level tx_ref / checkout_url if nested inside payment/data
    for (final String key in <String>[
      'tx_ref',
      'checkout_url',
      'payment_url',
      'status',
    ]) {
      if ((inner[key] == null || inner[key].toString().isEmpty) &&
          outer[key] != null) {
        inner[key] = outer[key];
      }
    }

    return inner;
  }

  PaymentServiceException _mapException(Object error) {
    if (error is PaymentServiceException) {
      return error;
    }

    if (error is FormatException) {
      return PaymentServiceException(
        message: 'The server returned invalid payment information.',
        code: 'INVALID_PAYMENT_RESPONSE',
        cause: error,
      );
    }

    return PaymentServiceException(
      message: _friendlyErrorMessage(error),
      code: 'PAYMENT_REQUEST_FAILED',
      cause: error,
    );
  }

  String _friendlyErrorMessage(Object error) {
    final String message = error.toString();

    if (message.toLowerCase().contains('timeout')) {
      return 'The payment server timed out. '
          'Check your connection and verify payment status before retrying.';
    }
    if (message.toLowerCase().contains('socket') ||
        message.toLowerCase().contains('connection')) {
      return 'Unable to connect to the payment server. '
          'Check your internet connection.';
    }
    if (message.toLowerCase().contains('401')) {
      return 'Your session has expired. Please sign in again.';
    }
    if (message.toLowerCase().contains('403')) {
      return 'You are not authorized to access this payment.';
    }
    if (message.toLowerCase().contains('404')) {
      return 'The requested payment could not be found.';
    }
    if (message.toLowerCase().contains('409')) {
      return 'This payment conflicts with an existing transaction. '
          'Check the payment status before trying again.';
    }
    if (message.toLowerCase().contains('422')) {
      return 'The payment request contains invalid information (422). $message';
    }

    return 'Unable to complete the payment request. '
        'Please check the payment status and try again.';
  }

  void _ensurePaymentsEnabled() {
    if (!electronicPaymentsEnabled) {
      throw const PaymentServiceException(
        message: 'Electronic payments are currently unavailable.',
        code: 'PAYMENTS_DISABLED',
      );
    }
  }

  static void _validateId(String value, String fieldName) {
    if (value.trim().isEmpty) {
      throw PaymentServiceException(
        message: '$fieldName is required.',
        code: 'INVALID_IDENTIFIER',
      );
    }
  }
}

/// ============================================================================
/// INTERNAL JSON HELPERS
/// ============================================================================

String _paymentString(dynamic value) {
  if (value == null) return '';
  return value.toString().trim();
}

String? _paymentOptionalString(dynamic value) {
  final String result = _paymentString(value);
  return result.isEmpty ? null : result;
}

double _paymentDouble(dynamic value) {
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value.trim()) ?? 0;
  return 0;
}

DateTime? _paymentDate(dynamic value) {
  if (value == null) return null;
  if (value is DateTime) return value;
  if (value is String) return DateTime.tryParse(value);
  return null;
}
