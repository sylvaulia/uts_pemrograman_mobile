import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../config.dart';
import 'api_client.dart';
import 'models.dart';
import 'token_store.dart';

enum AuthStatus { restoring, signedOut, signedIn, restoreFailed }

class AuthController extends ChangeNotifier {
  AuthController({TokenStore? tokenStore})
    : tokens = tokenStore ?? TokenStore() {
    api = ApiClient(tokenStore: tokens);
  }

  final TokenStore tokens;
  late final ApiClient api;
  AuthStatus status = AuthStatus.restoring;
  AppUser? user;
  StoreProfile? store;
  bool needsOnboarding = false;
  bool busy = false;
  String? message;
  Future<void>? _googleInitialization;
  StreamSubscription<GoogleSignInAuthenticationEvent>? _googleEvents;

  Future<void> prepareGoogle() => _googleInitialization ??= _initGoogle();

  Future<void> _initGoogle() async {
    final google = GoogleSignIn.instance;
    if (kIsWeb) {
      await google.initialize(clientId: googleWebClientId);
      _googleEvents = google.authenticationEvents.listen(
        (event) {
          if (event is GoogleSignInAuthenticationEventSignIn) {
            _loginWithIdToken(event.user.authentication.idToken);
          }
        },
        onError: (Object error) {
          if (error is GoogleSignInException &&
              error.code == GoogleSignInExceptionCode.canceled) {
            return;
          }
          message = 'Login Google gagal: $error';
          notifyListeners();
        },
      );
    } else {
      await google.initialize(serverClientId: googleWebClientId);
    }
  }

  @override
  void dispose() {
    _googleEvents?.cancel();
    super.dispose();
  }

  void _set(AuthStatus next, {AppUser? signedInUser, String? errorMessage}) {
    status = next;
    user = signedInUser;
    message = errorMessage;
    if (next != AuthStatus.signedIn) {
      store = null;
      needsOnboarding = false;
    }
    notifyListeners();
  }

  Future<void> restore() async {
    _set(AuthStatus.restoring);
    try {
      if (await tokens.refreshToken() == null) {
        _set(AuthStatus.signedOut);
        return;
      }
      await api.refreshOnce();
      final restoredUser = await api.me();
      final businessProfile = await api.businessMe();
      store = businessProfile.store;
      needsOnboarding = businessProfile.needsOnboarding;
      _set(AuthStatus.signedIn, signedInUser: restoredUser);
    } on ApiException catch (error) {
      await _handleSessionError(error);
    } catch (error) {
      _set(
        AuthStatus.restoreFailed,
        errorMessage: 'Gagal memulihkan sesi: $error',
      );
    }
  }

  Future<void> _handleSessionError(ApiException error) async {
    if (error.isTransient) {
      _set(AuthStatus.restoreFailed, errorMessage: _text(error));
    } else {
      await tokens.clear();
      _set(
        AuthStatus.signedOut,
        errorMessage: error.code == 'ACCOUNT_DISABLED'
            ? 'Akun ini tidak dapat digunakan.'
            : 'Sesi berakhir. Silakan login kembali.',
      );
    }
  }

  Future<void> signInWithGoogle() async {
    if (busy) return;
    busy = true;
    message = null;
    notifyListeners();
    try {
      await prepareGoogle();
      final account = await GoogleSignIn.instance.authenticate();
      await _exchange(account.authentication.idToken);
    } on GoogleSignInException catch (error) {
      if (error.code == GoogleSignInExceptionCode.canceled) {
        message = 'Login dibatalkan atau konfigurasi OAuth belum cocok. Pastikan dosen sudah mendaftarkan applicationId dan SHA-1 Android.';
      } else {
        message =
            'Login Google gagal (${error.code.name}): ${error.description ?? ''}';
      }
    } catch (error) {
      _handleLoginError(error);
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> _loginWithIdToken(String? idToken) async {
    if (busy) return;
    busy = true;
    message = null;
    notifyListeners();
    try {
      await _exchange(idToken);
    } catch (error) {
      _handleLoginError(error);
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> _exchange(String? idToken) async {
    if (idToken == null) {
      throw StateError(
        'Google tidak mengirim ID token. Periksa OAuth client ID.',
      );
    }
    final result = await api.loginWithGoogle(
      idToken: idToken,
      deviceName: kIsWeb
          ? 'Flutter Web'
          : 'Flutter ${defaultTargetPlatform.name}',
    );
    await tokens.save(result.tokens);
    final businessProfile = await api.businessMe();
    store = businessProfile.store;
    needsOnboarding = businessProfile.needsOnboarding;
    _set(AuthStatus.signedIn, signedInUser: result.user);
  }

  Future<void> completeStoreSetup({
    required String ownerName,
    required String phone,
    required String storeName,
    required String address,
  }) async {
    if (busy || status != AuthStatus.signedIn) return;
    busy = true;
    message = null;
    notifyListeners();
    try {
      store = await api.saveStoreProfile(
        ownerName: ownerName,
        phone: phone,
        storeName: storeName,
        address: address,
      );
      needsOnboarding = false;
    } catch (error) {
      _handleLoginError(error);
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  void _handleLoginError(Object error) {
    message = error is ApiException
        ? _text(error)
        : error is StateError
        ? error.message.toString()
        : 'Login gagal: $error';
    notifyListeners();
  }

  Future<void> logout() async {
    if (busy) return;
    busy = true;
    notifyListeners();
    String? logoutMessage;
    try {
      final refresh = await tokens.refreshToken();
      if (refresh != null) await api.logout(refresh);
    } catch (_) {
      logoutMessage =
          'Sesi lokal dihapus, tetapi server belum mengonfirmasi logout.';
    }
    await tokens.clear();
    try {
      await prepareGoogle();
      await GoogleSignIn.instance.signOut();
    } catch (_) {
      // Token sesi lokal sudah dibersihkan.
    }
    busy = false;
    _set(AuthStatus.signedOut, errorMessage: logoutMessage);
  }

  String _text(ApiException error) {
    switch (error.code) {
      case ApiException.network:
        return 'Tidak dapat terhubung ke server. Periksa koneksi lalu coba lagi.';
      case 'GOOGLE_TOKEN_INVALID':
        return 'Login Google tidak dapat diverifikasi. Coba lagi.';
      case 'ACCOUNT_DISABLED':
        return 'Akun ini tidak dapat digunakan.';
      case 'RATE_LIMITED':
        return 'Terlalu banyak percobaan. Tunggu sebentar lalu coba lagi.';
      case 'AUTH_PROVIDER_UNAVAILABLE':
      case 'SERVICE_UNAVAILABLE':
        return 'Layanan sedang sibuk. Coba lagi nanti.';
      default:
        return 'Terjadi kesalahan (${error.code}).';
    }
  }
}
