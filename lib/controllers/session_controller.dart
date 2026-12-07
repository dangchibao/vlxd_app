import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:get/get.dart';
import 'package:flutter/widgets.dart';

import '../data/firestore_repository.dart';
import '../data/store_connection.dart';
import '../data/sync/browser_connection.dart';

import '../domain/shop.dart';
import '../data/local/shop_snapshot_cache.dart';
import '../data/store_profile.dart';
import 'shop_controller.dart';

String loginEmail(String input, {String storeId = 'bay-hai'}) {
  final value = input.trim().toLowerCase();

  if (value.contains('@')) return value;

  var key = value;

  if (RegExp(r'^(\+84|84|0)\d{9}$').hasMatch(key)) {
    if (key.startsWith('+84')) {
      key = '0${key.substring(3)}';
    } else if (key.startsWith('84')) {
      key = '0${key.substring(2)}';
    }
  }

  if (!RegExp(r'^[a-z0-9_-]{3,40}$').hasMatch(key)) {
    throw ArgumentError('Nhập email, tên tài khoản hoặc số điện thoại hợp lệ.');
  }

  return '$key@accounts.${storeId == 'hai-soc' && key != 'admin' ? 'haisoc' : 'bayhai'}.invalid';
}

class SessionController extends GetxController with WidgetsBindingObserver {
  final FirebaseAuth auth;
  final FirebaseFirestore firestore;
  final ShopController shop;
  final ShopSnapshotCache? cache;
  final String storeId;
  CollectionReference<Json> get profiles =>
      firestore.collection(StoreProfile.profilesPath(storeId));
  CollectionReference<Json> get accountAudit =>
      firestore.collection(StoreProfile.auditPath(storeId));

  SessionController(
    this.auth,
    this.firestore,
    this.shop, {
    this.cache,
    this.storeId = 'bay-hai',
  }) {
    shop.confirmReadToken = _confirmReadToken;
  }

  Future<Json?> _readOfflineProfile(String uid) async {
    try {
      return await cache?.loadProfile(uid);
    } catch (_) {
      return null;
    }
  }

  Future<void> _updateCachedProfile(String uid, Json? profile) async {
    try {
      if (profile == null ||
          profile['active'] != true ||
          profile['mustChangePassword'] != false ||
          !['owner', 'sales'].contains(profile['role'])) {
        await cache?.saveProfile(uid, {'active': false});
      } else {
        await cache?.saveProfile(uid, {
          'active': true,
          'mustChangePassword': false,
          'role': profile['role'],
          'displayName': profile['displayName'],
        });
      }
    } catch (_) {
      // Local storage must not prevent an authenticated online session.
    }
  }

  StreamSubscription<User?>? _authSubscription;
  StreamSubscription<DocumentSnapshot<Json>>? _profile;
  Timer? _refreshTimer;
  VoidCallback? _stopBrowserEvents;
  Future<void>? _verification;
  int? _verificationGeneration;
  DateTime? _verificationStartedAt;
  DateTime? _awaySince;

  bool loading = true;
  bool mustChangePassword = false;

  String? error;
  StoreReadFailure? connectionFailure;

  int _generation = 0;
  int _profileEpoch = 0;

  // ============================================================
  // TRẠNG THÁI ĐỒNG BỘ
  // ============================================================

  /// Kiểm tra điều kiện cục bộ để bắt đầu đồng bộ.
  ///
  /// FirebaseCheckoutDispatcher vẫn phải xác minh
  /// quyền truy cập trực tiếp từ server.
  bool get canStartSync {
    final user = auth.currentUser;
    final actor = shop.actor;

    return user != null &&
        actor != null &&
        actor.id == user.uid &&
        !loading &&
        !mustChangePassword &&
        error == null;
  }

  /// Callback thông báo khi điều kiện đồng bộ thay đổi.
  /// Hiện chưa kết nối với SyncRuntime.
  void Function(bool canSync)? onSyncAvailabilityChanged;

  bool _lastSyncAvailability = false;

  void _notifySyncAvailability() {
    final available = canStartSync;

    if (available == _lastSyncAvailability) return;

    _lastSyncAvailability = available;
    onSyncAvailabilityChanged?.call(available);
  }

  /// Cập nhật giao diện và thông báo trạng thái đồng bộ.
  void _notifyStateChanged() {
    update();
    _notifySyncAvailability();
  }

  // ============================================================
  // ĐIỀU HƯỚNG VÀ QUẢN LÝ PHIÊN
  // ============================================================

  void _closeProtectedRoutes() {
    if (Get.key.currentState != null) {
      Get.until((route) => route.isFirst);
    }
  }

  @override
  void onInit() {
    super.onInit();
    WidgetsBinding.instance.addObserver(this);
    _stopBrowserEvents = listenForBrowserConnection(
      onOnline: () => unawaited(refreshFromServer()),
      onOffline: shop.markServerUnconfirmed,
    );
    _authSubscription = auth.authStateChanges().listen(
      _onAuth,
      onError: (Object e) {
        error = readableError(e);
        loading = false;
        _notifyStateChanged();
      },
    );
  }

  Future<void> _onAuth(User? user) async {
    _refreshTimer?.cancel();
    final generation = ++_generation;
    ++_profileEpoch;

    await _profile?.cancel();
    if (generation != _generation) return;
    _profile = null;

    _closeProtectedRoutes();

    await shop.clearSession();

    if (generation != _generation) return;

    mustChangePassword = false;
    connectionFailure = null;
    error = null;
    loading = user != null;

    _notifyStateChanged();

    if (user == null) {
      loading = false;
      _notifyStateChanged();
      return;
    }

    final cached = await _readOfflineProfile(user.uid);
    if (generation != _generation) return;
    if (cached?['active'] == true &&
        cached?['mustChangePassword'] == false &&
        ['owner', 'sales'].contains(cached?['role'])) {
      await _acceptProfile(user, generation, cached, fromCache: true);
    }
    if (generation != _generation) return;
    _refreshTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      final state = WidgetsBinding.instance.lifecycleState;
      if (state == null || state == AppLifecycleState.resumed) {
        unawaited(refreshFromServer());
      }
    });
    unawaited(refreshFromServer());
  }

  Future<void> _acceptProfile(
    User user,
    int generation,
    Json? p, {
    bool fromCache = false,
  }) async {
    if (generation != _generation || auth.currentUser?.uid != user.uid) return;
    final epoch = ++_profileEpoch;
    if (!fromCache) await _updateCachedProfile(user.uid, p);
    if (generation != _generation || epoch != _profileEpoch) return;
    connectionFailure = null;

    if (p == null ||
        p['active'] != true ||
        !['owner', 'sales'].contains(p['role'])) {
      mustChangePassword = false;

      _closeProtectedRoutes();

      await shop.clearSession();

      if (epoch != _profileEpoch || generation != _generation) {
        return;
      }

      error =
          'Tài khoản chưa được cấp quyền, đã bị khóa '
          'hoặc vị trí chưa được phép truy cập. '
          'Liên hệ chủ cửa hàng.';

      loading = false;
      _notifyStateChanged();
      return;
    }

    mustChangePassword = p['mustChangePassword'] == true;

    error = null;
    loading = false;

    if (mustChangePassword) {
      _closeProtectedRoutes();

      await shop.clearSession();

      if (epoch != _profileEpoch || generation != _generation) {
        return;
      }
    } else {
      final role = p['role'] == 'owner' ? Role.owner : Role.sales;

      final displayName = (p['displayName'] as String?)?.trim();

      if (shop.actor?.id != user.uid ||
          shop.actor?.role != role ||
          shop.actor?.displayName != displayName) {
        _closeProtectedRoutes();

        await shop.connect(Actor(user.uid, role, displayName: displayName));

        if (epoch != _profileEpoch || generation != _generation) {
          return;
        }
      }
    }

    if (epoch == _profileEpoch && generation == _generation) {
      _notifyStateChanged();
    }
  }

  Future<void> refreshFromServer() {
    final user = auth.currentUser;
    if (user == null) return Future<void>.value();
    final generation = _generation;
    if (_verificationGeneration == generation && _verification != null) {
      return _verification!;
    }
    _verificationGeneration = generation;
    _verificationStartedAt = DateTime.now();
    return _verification = _verifyAndRefresh(user, generation).whenComplete(() {
      if (_verificationGeneration == generation) _verification = null;
    });
  }

  /// The sync button: checks access in the background and answers for the
  /// store data within a few seconds. Joins checks already running.
  Future<String> syncNow() async {
    final started = _verificationStartedAt;
    if (_verification != null &&
        started != null &&
        DateTime.now().difference(started) > const Duration(seconds: 12)) {
      // A check waiting this long is stuck on a dropped connection.
      shop.reopenConnection();
    }
    unawaited(refreshFromServer());
    return shop.syncNow();
  }

  Future<void> _confirmReadToken(String uid, bool force) async {
    final current = auth.currentUser ??
        await auth.authStateChanges()
            .timeout(const Duration(seconds: 8))
            .firstWhere((user) => user != null);
    if (current?.uid != uid) {
      throw FirebaseAuthException(code: 'unauthenticated');
    }
    final token = await current!.getIdToken(force);
    if (token == null || token.isEmpty || auth.currentUser?.uid != uid) {
      throw FirebaseAuthException(code: 'unauthenticated');
    }
  }

  Future<void> _verifyAndRefresh(User user, int generation) async {
    final epoch = _profileEpoch;
    bool current() => generation == _generation &&
        (auth.currentUser?.uid ?? user.uid) == user.uid;
    try {
      final profile = await readStoreWithRetry(
        token: (force) => _confirmReadToken(user.uid, force),
        read: (timeout) => FirestoreRepository.readServerSnapshot(
          profiles.doc(user.uid).get(const GetOptions(source: Source.server)),
          (snapshot) => snapshot.metadata,
          timeout: timeout,
        ),
        step: 'Kiểm tra quyền cửa hàng',
        isCurrent: current,
        onFailure: StoreConnectionLog.add,
        // One small document: longer means the connection is stuck.
        firstTimeout: const Duration(seconds: 10),
        reconnect: shop.reconnectServer,
      );
      if (!current()) return;
      if (epoch == _profileEpoch) {
        await _acceptProfile(user, generation, profile.data());
      }
      if (!current()) return;
      _watchProfile(user, generation);
      // A store check that has just succeeded is not repeated.
      if (canStartSync) {
        await shop.refreshFromServer(
          unlessConfirmedWithin: const Duration(seconds: 10),
        );
      }
    } on StoreReadFailure catch (failure) {
      if (!current() || epoch != _profileEpoch) return;
      final denied = StoreReadFailure.accessDenied(failure.code);
      if (denied) {
        _closeProtectedRoutes();
        await _updateCachedProfile(user.uid, null);
        if (!current() || epoch != _profileEpoch) return;
        await shop.clearSession();
        if (!current() || epoch != _profileEpoch) return;
      }
      if (shop.actor != null) {
        shop.markServerUnconfirmed(failure);
      } else {
        connectionFailure = failure;
        loading = false;
        _notifyStateChanged();
      }
    }
  }

  void _watchProfile(User user, int generation) {
    if (_profile != null) return;
    _profile = profiles.doc(user.uid).snapshots(includeMetadataChanges: true).listen(
      (snapshot) {
        if (snapshot.metadata.isFromCache || snapshot.metadata.hasPendingWrites) return;
        unawaited(_acceptProfile(user, generation, snapshot.data()));
      },
      onError: (Object error) {
        if (generation != _generation) return;
        StoreConnectionLog.add(StoreReadFailure(
          'Theo dõi quyền cửa hàng', StoreReadFailure.codeOf(error),
        ));
        unawaited(refreshFromServer());
      },
      onDone: () {
        if (generation == _generation) _profile = null;
      },
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final away = _awaySince;
      _awaySince = null;
      // iPhone closes the connection of an app left in the background, and
      // Firestore may not notice: reopen it rather than wait on it.
      final reopen = away != null &&
          DateTime.now().difference(away) > const Duration(seconds: 30);
      unawaited(() async {
        if (reopen) {
          await shop
              .reconnectServer(afterAbsence: true)
              .catchError((Object _) => false);
        }
        await refreshFromServer();
      }());
    } else if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      _awaySince ??= DateTime.now();
    }
  }

  // ============================================================
  // ĐĂNG NHẬP
  // ============================================================

  Future<void> signIn(String account, String password) async {
    loading = true;
    error = null;
    connectionFailure = null;

    _notifyStateChanged();

    try {
      await auth.signInWithEmailAndPassword(
        email: loginEmail(account, storeId: storeId),
        password: password,
      );
    } catch (e) {
      loading = false;
      error = readableError(e);
      _notifyStateChanged();
    }
  }

  // ============================================================
  // ĐĂNG XUẤT
  // ============================================================

  Future<void> signOut() async {
    _closeProtectedRoutes();

    // Ngăn bắt đầu đồng bộ mới trước khi đăng xuất.
    loading = true;
    _notifyStateChanged();

    try {
      final uid = auth.currentUser?.uid;
      await auth.signOut();
      if (uid != null) await _updateCachedProfile(uid, null);

      error = null;

      await shop.clearSession();
    } finally {
      loading = false;
      _notifyStateChanged();
    }
  }

  // ============================================================
  // ĐỔI MẬT KHẨU
  // ============================================================

  Future<void> changePassword(String current, String next) async {
    if (next.length < 10 || current == next) {
      throw ArgumentError(
        'Mật khẩu mới cần ít nhất 10 ký tự '
        'và khác mật khẩu cũ.',
      );
    }

    final user = auth.currentUser;

    if (user == null || user.email == null) {
      throw StateError('Chưa đăng nhập.');
    }

    await user.reauthenticateWithCredential(
      EmailAuthProvider.credential(email: user.email!, password: current),
    );

    await user.updatePassword(next);

    await profiles.doc(user.uid).update({'mustChangePassword': false});
  }

  // ============================================================
  // XỬ LÝ LỖI FIREBASE
  // ============================================================

  static String readableError(Object e) {
    if (e is FirebaseException) {
      return switch (e.code) {
        'invalid-credential' ||
        'wrong-password' ||
        'user-not-found' => 'Tài khoản hoặc mật khẩu không đúng.',

        'permission-denied' =>
          'Firestore chưa cấp quyền. '
              'Cần hồ sơ users và Security Rules '
              'được chủ xác nhận triển khai.',

        'unavailable' || 'network-request-failed' =>
          'Không kết nối được máy chủ. '
              'Kiểm tra mạng rồi thử lại.',

        'too-many-requests' =>
          'Thử quá nhiều lần. '
              'Vui lòng chờ rồi thử lại.',

        'user-disabled' => 'Tài khoản đã bị khóa.',

        _ =>
          'Firebase: ${e.code}. '
              'Vui lòng kiểm tra cấu hình hoặc liên hệ chủ.',
      };
    }

    return e.toString();
  }

  // ============================================================
  // GIẢI PHÓNG TÀI NGUYÊN
  // ============================================================

  @override
  void onClose() {
    ++_generation;
    ++_profileEpoch;
    _stopRefreshEvents();
    _authSubscription?.cancel();
    _profile?.cancel();

    onSyncAvailabilityChanged = null;

    super.onClose();
  }

  void _stopRefreshEvents() {
    WidgetsBinding.instance.removeObserver(this);
    _refreshTimer?.cancel();
    _stopBrowserEvents?.call();
    _stopBrowserEvents = null;
  }

  Future<void> shutdown() async {
    _stopRefreshEvents();
    ++_generation;
    ++_profileEpoch;
    await _authSubscription?.cancel();
    await _profile?.cancel();
    await shop.clearSession();
  }
}
