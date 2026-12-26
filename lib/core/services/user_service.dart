import 'dart:convert';
import 'package:universal_io/io.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../models/hrms_models.dart';
import '../utils/secure_log.dart';
import 'crash_reporting_service.dart';
import 'employee_realtime_service.dart';
import 'location_service.dart';
import 'notification_realtime_service.dart';
import 'tenant_entitlement_service.dart';
import '../../features/manager/repositories/team_management_repo.dart';

class UserService extends ChangeNotifier {
  static final UserService instance = UserService._internal();
  UserService._internal();

  static const String _kCachedUserKey = 'sp_cached_user_model_v1';
  static const String _kIsLoggedInKey = 'sp_is_logged_in_v1';
  static const String _kExplicitLoggedOutKey = 'sp_explicit_logged_out_v1';
  static const String _kAuthEmailKey = 'sp_auth_email_v1';
  static const String _kEmployeeUuidKey = 'sp_employee_uuid_v1';

  bool _isLoggedIn = false;
  bool get isLoggedIn => _isLoggedIn;

  Future<bool> isExplicitlyLoggedOut() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_kExplicitLoggedOutKey) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Neutral placeholder used while logged out — never exposes dummy data.
  static const UserModel _guestUser = UserModel(
    name: 'Guest',
    firstName: 'Guest',
    employeeId: '',
    designation: '',
    department: '',
    role: 'EMPLOYEE',
    machinePin: '',
    campus: '',
    approvedLocation: ApprovedWorkLocation(
      name: 'Office',
      latitude: 0,
      longitude: 0,
      allowedRadiusMeters: 100,
    ),
    shiftStart: '09:30 AM',
    shiftEnd: '06:30 PM',
    leaveBalanceDays: 0,
    employmentType: 'Full Time',
    personalEmail: '',
    contactNumber: '',
    address: '',
  );

  UserModel _currentUser = _guestUser;
  UserModel get currentUser => _currentUser;
  List<UserModel> get availableUsers => _isLoggedIn ? [_currentUser] : [];

  /// Fail-safe local filesystem file path for indestructible session persistence
  Future<File?> _getLocalSessionFile() async {
    if (kIsWeb) return null;
    try {
      final dir = await getApplicationDocumentsDirectory();
      return File('${dir.path}/user_session_v2.json');
    } catch (_) {
      return null;
    }
  }

  /// Checks whether a valid persistent login flag is stored on this device
  Future<bool> isSessionPersisted() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_kExplicitLoggedOutKey) == true) {
        return false;
      }
      if (_isLoggedIn && _currentUser.name.isNotEmpty && _currentUser.name != 'Guest') {
        return true;
      }
      final raw = prefs.getString(_kCachedUserKey);
      final flag = prefs.getBool(_kIsLoggedInKey) ?? false;
      if (raw != null && raw.trim().isNotEmpty && flag) {
        return true;
      }
      if (flag) return true;

      // Fail-safe: check filesystem backup file only if not explicitly logged out
      final file = await _getLocalSessionFile();
      if (file != null && await file.exists()) {
        final content = await file.readAsString();
        if (content.trim().isNotEmpty && flag) {
          return true;
        }
      }
    } catch (_) {}
    return false;
  }

  /// Restores user profile instantly from local device storage without waiting for network
  Future<UserModel?> loadCachedUser() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_kExplicitLoggedOutKey) == true) {
        return null;
      }

      // If already in-memory, return immediately
      if (_isLoggedIn && _currentUser.name.isNotEmpty && _currentUser.name != 'Guest') {
        return _currentUser;
      }

      final isFlagged = prefs.getBool(_kIsLoggedInKey) ?? false;
      final rawJson = prefs.getString(_kCachedUserKey);
      if (rawJson != null && rawJson.trim().isNotEmpty && isFlagged) {
        final map = jsonDecode(rawJson) as Map<String, dynamic>;
        final user = UserModel.fromJson(map);
        final isValidEmp = user.name.isNotEmpty && user.name != 'Guest';
        if (isValidEmp) {
          _currentUser = user;
          _isLoggedIn = true;
          notifyListeners();
          secureLog('[UserService] Restored cached session from SharedPreferences: ${user.name} (${user.employeeId})');
          return user;
        }
      }
    } catch (e, st) {
      secureLog('[UserService] Notice reading SharedPreferences: $e\n$st');
    }

    // 2. Secondary fail-safe storage: Local filesystem session file
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_kExplicitLoggedOutKey) == true) return null;
      final isFlagged = prefs.getBool(_kIsLoggedInKey) ?? false;
      if (!isFlagged) return null;

      final file = await _getLocalSessionFile();
      if (file != null && await file.exists()) {
        final rawJson = await file.readAsString();
        if (rawJson.trim().isNotEmpty) {
          final map = jsonDecode(rawJson) as Map<String, dynamic>;
          final user = UserModel.fromJson(map);
          final isValidEmp = user.name.isNotEmpty && user.name != 'Guest';
          if (isValidEmp) {
            _currentUser = user;
            _isLoggedIn = true;
            try {
              await prefs.setString(_kCachedUserKey, rawJson);
            } catch (_) {}
            notifyListeners();
            secureLog('[UserService] Restored cached session from filesystem backup: ${user.name} (${user.employeeId})');
            return user;
          }
        }
      }
    } catch (e, st) {
      secureLog('[UserService] Notice reading filesystem backup session: $e\n$st');
    }

    return null;
  }

  /// Explicitly write UserModel to device disk storage (both SharedPreferences + atomic file)
  Future<void> persistUser(UserModel newUser) async {
    // Strict Guard: Never persist a Guest / dummy user model
    if (newUser.name == 'Guest' || newUser.name.trim().isEmpty) {
      secureLog('[UserService] Refusing to persist empty or Guest user model');
      return;
    }

    try {
      final userJson = jsonEncode(newUser.toJson());

      // 1. Commit to SharedPreferences
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_kExplicitLoggedOutKey, false);
      await prefs.setString(_kCachedUserKey, userJson);
      await prefs.setBool(_kIsLoggedInKey, true);
      if (newUser.officeEmail != null && newUser.officeEmail!.isNotEmpty) {
        await prefs.setString(_kAuthEmailKey, newUser.officeEmail!);
      } else if (newUser.personalEmail.isNotEmpty) {
        await prefs.setString(_kAuthEmailKey, newUser.personalEmail);
      }
      if (newUser.employeeUuid != null && newUser.employeeUuid!.isNotEmpty) {
        await prefs.setString(_kEmployeeUuidKey, newUser.employeeUuid!);
      }

      // 2. Commit atomic flush to persistent local file on device
      try {
        final file = await _getLocalSessionFile();
        if (file != null) {
          await file.writeAsString(userJson, flush: true);
        }
      } catch (fileErr) {
        secureLog('[UserService] Notice persisting file backup: $fileErr');
      }

      secureLog('[UserService] Successfully persisted user ${newUser.name} (${newUser.employeeId}) to redundant disk storage (jsonLen=${userJson.length})');
    } catch (e, st) {
      secureLog('[UserService] Failed to persist user model to storage: $e\n$st');
    }
  }

  void setUser(UserModel newUser) {
    final previousId = _isLoggedIn ? _currentUser.dataId : null;
    _currentUser = newUser;
    _isLoggedIn = true;

    if (previousId != newUser.dataId) {
      logProcess(
        'SESSION',
        'Active employee session -> ${newUser.name} (${newUser.employeeId})',
      );
    }

    notifyListeners();

    // Persist to local disk storage
    persistUser(newUser);

    // Track user in Crashlytics for error reports
    CrashReportingService.instance.setUser(
      userId: newUser.dataId,
      email: newUser.officeEmail ?? newUser.personalEmail,
      name: newUser.name,
    );
    CrashReportingService.instance.setCustomKey('employee_code', newUser.employeeId);
    CrashReportingService.instance.setCustomKey('department', newUser.department);
    CrashReportingService.instance.setCustomKey('role', newUser.role);

    // Automatically initialize/subscribe to real-time channels when logged in
    if (newUser.dataId.isNotEmpty && previousId != newUser.dataId) {
      EmployeeRealtimeService.instance.subscribe(
        newUser.dataId,
        authEmail: newUser.officeEmail ?? newUser.personalEmail,
      );
      NotificationRealtimeService.instance.subscribe(newUser.dataId);
      LocationService.instance.refreshLocationsAndEvaluate();
      TenantEntitlementService.instance.syncFromSupabase(
        organizationId: newUser.organizationId ?? newUser.companyId,
      );
    }
  }

  /// Prunes temporary PDF/image files and clears Flutter's in-memory image cache
  Future<void> purgeAppCache({Duration maxAge = Duration.zero}) async {
    try {
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();
    } catch (_) {}

    if (kIsWeb) return;
    try {
      final tempDir = await getTemporaryDirectory();
      if (await tempDir.exists()) {
        final now = DateTime.now();
        await for (final entity in tempDir.list(followLinks: false)) {
          try {
            if (maxAge == Duration.zero) {
              await entity.delete(recursive: true);
            } else {
              final stat = await entity.stat();
              if (now.difference(stat.modified) > maxAge) {
                await entity.delete(recursive: true);
              }
            }
          } catch (_) {}
        }
      }
    } catch (_) {}
  }

  Future<void> clearUser({bool explicitLogout = true}) async {
    final wasLoggedIn = _isLoggedIn;
    final prevName = _currentUser.name;
    final prevCode = _currentUser.employeeId;
    _currentUser = _guestUser;
    _isLoggedIn = false;

    // Clean up local disk storage (both SharedPreferences and filesystem backup)
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_kExplicitLoggedOutKey, explicitLogout);
      await prefs.setBool(_kIsLoggedInKey, false);
      await prefs.remove(_kCachedUserKey);
      await prefs.remove(_kAuthEmailKey);
      await prefs.remove(_kEmployeeUuidKey);

      // Purge any residual auth/cache keys
      final allKeys = prefs.getKeys().toList();
      for (final k in allKeys) {
        if (k.startsWith('sb-') ||
            k.startsWith('flutter.sb-') ||
            k.startsWith('sp_attendance_') ||
            k.startsWith('sp_cached_')) {
          await prefs.remove(k);
        }
      }

      final file = await _getLocalSessionFile();
      if (file != null && await file.exists()) {
        await file.delete();
      }
      await purgeAppCache();
      secureLog('[UserService] Cleared persistent user storage & app cache from all layers');
    } catch (_) {}

    if (wasLoggedIn) {
      logSessionBanner(
        event: 'USER SESSION CLEARED (prev: $prevName [$prevCode])',
        isLoggedIn: false,
      );
      // Clear Crashlytics user identity
      CrashReportingService.instance.clearUser();

      // Cleanly remove all real-time channels on logout
      EmployeeRealtimeService.instance.unsubscribe();
      NotificationRealtimeService.instance.unsubscribe();
      LocationService.instance.unsubscribeRealtime();
      TenantEntitlementService.instance.reset();
      TeamManagementRepo.instance.resetOnLogout();
    }

    notifyListeners();
  }

  void switchUser(UserModel newUser) {
    setUser(newUser);
  }

  void updateProfileImage(String imagePath) {
    if (_currentUser.profileImage == imagePath) {
      return; // Prevent flickering loop
    }

    _currentUser = _currentUser.copyWith(profileImage: imagePath);
    notifyListeners();
  }

  void updateEmergencyContact(EmergencyContactModel newContact) {
    _currentUser = _currentUser.copyWith(emergencyContact: newContact);
    notifyListeners();
  }
}
