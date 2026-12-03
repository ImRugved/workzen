import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:get_storage/get_storage.dart';
import 'package:http/http.dart' as http;
import 'package:in_app_update/in_app_update.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:restart_app/restart_app.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';
import '../services/notification_service.dart';
import '../utils/logger.dart';

/// Outcome of a check or install, for the screen to show a banner.
enum UpdateOutcome {
  updateAvailable,
  upToDate,
  installed,
  restartRequired,
  unavailable,
  error,
}

class UpdateResult {
  final UpdateOutcome outcome;
  final String? message;

  const UpdateResult(this.outcome, [this.message]);
}

/// What happened when the user asked to restart the app.
enum RestartOutcome {
  /// The app is restarting itself.
  restarting,

  /// This platform cannot restart an app by itself (iOS): ask the user to close
  /// it and open it again.
  manualRequired,
  failed,
}

/// Software updates (Shorebird code push) for the whole app: versions, checks,
/// the download and the restart that applies it. One instance is shared by the
/// Software Update screen and the update banner on both dashboards (see
/// main.dart), so a download started in one place shows in the other.
///
/// Shorebird works only in release builds made with `shorebird release`; in a
/// debug build [isUpdaterAvailable] is false and nothing is offered.
class UpdateCheckProvider with ChangeNotifier {
  final ShorebirdUpdater _updater = ShorebirdUpdater();

  bool _isChecking = false;
  bool _isDownloading = false;
  bool _isUpdateAvailable = false;
  // A patch is downloaded and waits for the app to be restarted
  bool _isRestartRequired = false;
  double _downloadProgress = 0.0;
  String _currentVersion = '';
  String _latestVersion = '';
  final String _updateChannel = 'stable';
  String _lastChecked = 'Never';
  DateTime? _lastCheckedAt;
  int? _currentPatchNumber;
  bool _disposed = false;

  bool get isChecking => _isChecking;
  bool get isDownloading => _isDownloading;
  bool get isUpdateAvailable => _isUpdateAvailable;
  bool get isRestartRequired => _isRestartRequired;
  double get downloadProgress => _downloadProgress;
  String get currentVersion => _currentVersion;
  String get latestVersion => _latestVersion;
  String get updateChannel => _updateChannel;
  String get lastChecked => _lastChecked;
  int? get currentPatchNumber => _currentPatchNumber;

  /// False in debug builds and on a build that was not made by Shorebird.
  bool get isUpdaterAvailable => _updater.isAvailable;

  /// Android can restart itself; iOS asks the user to close and reopen.
  bool get canRestartAutomatically => Platform.isAndroid;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  // The patch that starts running after the next restart (one already
  // downloaded), or null
  int? _nextPatchNumber;
  int? get nextPatchNumber => _nextPatchNumber;

  Future<void> loadAppInfo() async {
    try {
      final packageInfo = await PackageInfo.fromPlatform();
      final currentPatch = isUpdaterAvailable
          ? await _updater.readCurrentPatch()
          : null;

      _currentVersion = '${packageInfo.version} (${packageInfo.buildNumber})';
      _currentPatchNumber = currentPatch?.number;
      await _readNextPatch();
      _notify();
    } catch (e) {
      logDebug('Error loading app info: $e');
    }
  }

  // The downloaded patch waiting for a restart, shown next to the running one
  Future<void> _readNextPatch() async {
    try {
      final next = isUpdaterAvailable ? await _updater.readNextPatch() : null;
      // Only a patch different from the running one is "next"
      _nextPatchNumber = next != null && next.number != _currentPatchNumber
          ? next.number
          : null;
    } catch (e) {
      logDebug('Could not read the next patch: $e');
      _nextPatchNumber = null;
    }
  }

  // --- A new version in the store (Google Play / App Store) ---

  bool _isStoreUpdateAvailable = false;
  String _storeVersion = '';
  String? _storeUrl;
  AppUpdateInfo? _playInfo;
  DateTime? _storeCheckedAt;

  /// True when the store has a newer version than the one installed.
  bool get isStoreUpdateAvailable => _isStoreUpdateAvailable;

  /// The store's newer version for the screen: "1.0.8" on the App Store, "build
  /// 9" on Google Play (it only gives the build number).
  String get storeVersionLabel => Platform.isIOS
      ? _storeVersion
      : (_storeVersion.isEmpty ? '' : 'build $_storeVersion');

  /// "Google Play" or "App Store", for the banner text.
  String get storeName => Platform.isIOS ? 'App Store' : 'Google Play';

  /// Asks the store whether a newer version exists. On Android it asks Google
  /// Play (only works for a build installed from Play, internal testing
  /// included); on iOS it looks the app up in the App Store. Any failure just
  /// means "no update shown".
  Future<void> checkStoreUpdate() async {
    try {
      if (Platform.isAndroid) {
        final info = await InAppUpdate.checkForUpdate();
        _playInfo = info;
        _isStoreUpdateAvailable =
            info.updateAvailability == UpdateAvailability.updateAvailable;
        _storeVersion = '${info.availableVersionCode ?? ''}';
      } else if (Platform.isIOS) {
        final package = await PackageInfo.fromPlatform();
        // The App Store lists an app per country: ask the phone's country, or
        // the app is "not found" when it is not sold in the default one
        final country = Platform.localeName.contains('_')
            ? Platform.localeName.split('_').last.toLowerCase()
            : '';
        final response = await http
            .get(
              Uri.parse(
                'https://itunes.apple.com/lookup?bundleId=${package.packageName}'
                '${country.length == 2 ? '&country=$country' : ''}',
              ),
            )
            .timeout(const Duration(seconds: 10));
        final results = (jsonDecode(response.body)['results'] as List?) ?? [];
        if (results.isEmpty) {
          _isStoreUpdateAvailable = false;
        } else {
          final store = results.first as Map<String, dynamic>;
          _storeVersion = '${store['version']}';
          _storeUrl = store['trackViewUrl']?.toString();
          _isStoreUpdateAvailable = _isNewer(_storeVersion, package.version);
        }
      }
    } catch (e) {
      // Not installed from the store, no network, ...: nothing to offer
      logDebug('Store update check: $e');
      _isStoreUpdateAvailable = false;
    }
    _storeCheckedAt = DateTime.now();
    _notify();
    if (_isStoreUpdateAvailable) unawaited(_notifyStoreOnce());
  }

  // true when version [a] is higher than [b] ("1.0.6" > "1.0.5")
  bool _isNewer(String a, String b) {
    final x = a.split('.').map((p) => int.tryParse(p) ?? 0).toList();
    final y = b.split('.').map((p) => int.tryParse(p) ?? 0).toList();
    for (var i = 0; i < 3; i++) {
      final left = i < x.length ? x[i] : 0;
      final right = i < y.length ? y[i] : 0;
      if (left != right) return left > right;
    }
    return false;
  }

  /// Starts the store update: Google's update screen on Android, the App Store
  /// page on iOS. Returns a message to show when it did not start.
  Future<String?> startStoreUpdate() async {
    try {
      if (Platform.isAndroid) {
        final info = _playInfo;
        if (info == null) return 'The update is not ready. Try again.';
        if (info.immediateUpdateAllowed) {
          // Google's full screen update; the app restarts itself when done
          await InAppUpdate.performImmediateUpdate();
        } else {
          // Downloads in the background after the person agrees; it can only
          // be completed (and the app restarted) once it has downloaded
          final result = await InAppUpdate.startFlexibleUpdate();
          if (result != AppUpdateResult.success) return null;
          await InAppUpdate.installUpdateListener
              .firstWhere((status) => status == InstallStatus.downloaded)
              .timeout(const Duration(minutes: 10));
          await InAppUpdate.completeFlexibleUpdate();
        }
        return null;
      }
      final url = _storeUrl;
      if (url == null) return 'Open the App Store to update the app.';
      final opened = await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      );
      return opened ? null : 'Could not open the App Store.';
    } catch (e) {
      logDebug('Store update failed: $e');
      return 'Could not start the update. Try again from the store.';
    }
  }

  static const String _storeNotifiedKey = 'store_update_notified_version';

  // The notification, once for each store version
  Future<void> _notifyStoreOnce() async {
    try {
      final box = GetStorage();
      if (box.read<String>(_storeNotifiedKey) == _storeVersion) return;
      if (await PushNotificationsService.showUpdateAvailable(
        body:
            'A new version of SeenIT is on $storeName. Open the app and tap Update.',
      )) {
        await box.write(_storeNotifiedKey, _storeVersion);
      }
    } catch (e) {
      logDebug('Could not remember the store update notification: $e');
    }
  }

  /// Quiet check for the dashboards: at most once every [minGap], and nothing
  /// is shown for "up to date" or errors (the banner appears only when there is
  /// something to do). Returns nothing; the banner listens to the provider.
  Future<void> autoCheck({
    Duration minGap = const Duration(minutes: 30),
  }) async {
    // A new version in the store: checked on its own, also in builds that
    // cannot take code patches
    final storeChecked = _storeCheckedAt;
    if (storeChecked == null ||
        DateTime.now().difference(storeChecked) >= minGap) {
      unawaited(checkStoreUpdate());
    }

    if (!isUpdaterAvailable || _isChecking || _isDownloading) return;
    final last = _lastCheckedAt;
    if (last != null && DateTime.now().difference(last) < minGap) return;
    await checkForUpdates();
  }

  /// Returns null when a check is already running.
  Future<UpdateResult?> checkForUpdates() async {
    if (_isChecking) return null;

    if (!isUpdaterAvailable) {
      return const UpdateResult(
        UpdateOutcome.unavailable,
        'Updates work only in the released app, not in a debug build.',
      );
    }

    UpdateResult result;
    try {
      _isChecking = true;
      _notify();

      final status = await _updater.checkForUpdate();
      switch (status) {
        case UpdateStatus.outdated:
          _isUpdateAvailable = true;
          _isRestartRequired = false;
          _latestVersion = 'New version available';
          result = const UpdateResult(UpdateOutcome.updateAvailable);
          // The banner is shown; the phone also gets a notification, once
          // per update
          unawaited(_notifyOnce());
        case UpdateStatus.restartRequired:
          // Already downloaded earlier (maybe by the automatic update at launch)
          _isUpdateAvailable = false;
          _isRestartRequired = true;
          await _readNextPatch();
          result = const UpdateResult(UpdateOutcome.restartRequired);
        case UpdateStatus.upToDate:
          _isUpdateAvailable = false;
          result = const UpdateResult(UpdateOutcome.upToDate);
        case UpdateStatus.unavailable:
          _isUpdateAvailable = false;
          result = const UpdateResult(
            UpdateOutcome.unavailable,
            'Updates are not available in this build.',
          );
      }

      final now = DateTime.now();
      _lastCheckedAt = now;
      _lastChecked = DateFormat('hh:mm a').format(now);
    } catch (e) {
      logDebug('Error checking for update: $e');
      result = UpdateResult(
        UpdateOutcome.error,
        'Failed to check for updates: $e',
      );
    } finally {
      _isChecking = false;
      _notify();
    }
    return result;
  }

  static const String _notifiedKey = 'update_notified_for_patch';

  // Sends the "update available" notification once for each update: the patch
  // this phone runs when it was told is remembered, so a later patch (the phone
  // then runs a newer one) tells again, and the 30 minute checks never repeat it
  Future<void> _notifyOnce() async {
    try {
      final box = GetStorage();
      final running = _currentPatchNumber ?? 0;
      if (box.read<int>(_notifiedKey) == running) return;
      if (await PushNotificationsService.showUpdateAvailable()) {
        await box.write(_notifiedKey, running);
      }
    } catch (e) {
      logDebug('Could not remember the update notification: $e');
    }
  }

  /// Returns null when a download is already running.
  Future<UpdateResult?> downloadAndInstall() async {
    if (_isDownloading) return null;

    UpdateResult result;
    Timer? progressTimer;
    try {
      _isDownloading = true;
      _downloadProgress = 0.0;
      _notify();

      final updateFuture = _updater.update();

      // The updater has no progress callback, so the bar is simulated up to 95%
      progressTimer = Timer.periodic(const Duration(milliseconds: 100), (
        timer,
      ) {
        if (_downloadProgress < 0.95) {
          _downloadProgress += 0.01;
          _notify();
        } else {
          timer.cancel();
        }
      });

      await updateFuture;
      _downloadProgress = 1.0;
      // Installed: the new code runs the next time the app starts
      _isUpdateAvailable = false;
      _isRestartRequired = true;
      await _readNextPatch();
      result = const UpdateResult(UpdateOutcome.installed);
    } on Exception catch (e) {
      logDebug('Error downloading update: $e');
      result = UpdateResult(
        UpdateOutcome.error,
        'Failed to download update: $e',
      );
    } finally {
      progressTimer?.cancel();
      _isDownloading = false;
      _notify();
    }
    return result;
  }

  /// Restarts the app so the downloaded update starts running. Android does it
  /// by itself (a full restart: the old process is ended, which is what lets
  /// the new code load). iOS has no way to restart an app, so the caller tells
  /// the user to close it from the app switcher and open it again.
  Future<RestartOutcome> restartApp() async {
    if (!canRestartAutomatically) return RestartOutcome.manualRequired;

    try {
      final result = await Restart.restartApp(forceKill: true);
      if (!result.success) {
        logDebug('Restart failed: ${result.code} ${result.message}');
        return RestartOutcome.failed;
      }
      return RestartOutcome.restarting;
    } catch (e) {
      logDebug('Error restarting the app: $e');
      return RestartOutcome.failed;
    }
  }
}
