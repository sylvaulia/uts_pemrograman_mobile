class AppUser {
  const AppUser({
    required this.id,
    required this.emailVerified,
    this.email,
    this.name,
    this.pictureUrl,
  });

  final String id;
  final String? email;
  final bool emailVerified;
  final String? name;
  final String? pictureUrl;

  factory AppUser.fromJson(Map<String, dynamic> json) => AppUser(
    id: json['id'] as String,
    email: json['email'] as String?,
    emailVerified: json['email_verified'] as bool? ?? false,
    name: json['name'] as String?,
    pictureUrl: json['picture_url'] as String?,
  );
}

class Tokens {
  const Tokens({
    required this.accessToken,
    required this.refreshToken,
    required this.refreshExpiresAt,
  });

  final String accessToken;
  final String refreshToken;
  final DateTime refreshExpiresAt;

  factory Tokens.fromJson(Map<String, dynamic> json) => Tokens(
    accessToken: json['access_token'] as String,
    refreshToken: json['refresh_token'] as String,
    refreshExpiresAt: DateTime.parse(json['refresh_expires_at'] as String),
  );
}

class ApiException implements Exception {
  const ApiException({
    required this.code,
    required this.message,
    this.status,
    this.requestId,
  });

  final String code;
  final String message;
  final int? status;
  final String? requestId;

  static const network = 'NETWORK_ERROR';

  bool get isTransient =>
      code == network ||
      code == 'SERVICE_UNAVAILABLE' ||
      code == 'AUTH_PROVIDER_UNAVAILABLE';

  @override
  String toString() => 'ApiException($code, $status, $message, $requestId)';
}
