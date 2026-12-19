/// Endpoint OAuth backend Google yang disediakan pada contoh dosen.
const authApiBaseUrl = String.fromEnvironment(
  'AUTH_API_BASE_URL',
  defaultValue: 'https://googleservice.nxt.my.id/api/v1',
);

/// Web OAuth client ID dari contoh integrasi dosen (bukan client secret).
const googleWebClientId = String.fromEnvironment(
  'GOOGLE_WEB_CLIENT_ID',
  defaultValue: '719232078562-i0boknpj6iqfnni8q2e9gsum4cfc2t0b.apps.googleusercontent.com',
);

/// Endpoint bisnis Kulakan untuk profil toko dan data operasional.
const businessApiBaseUrl = String.fromEnvironment(
  'BUSINESS_API_BASE_URL',
  defaultValue: 'https://kulakan.nxt.my.id/api/v1',
);
