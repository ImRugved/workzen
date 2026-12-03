import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:provider/provider.dart';
import '../constants/const_textstyle.dart';
import '../constants/constant_button.dart';
import '../constants/constant_colors.dart';
import '../constants/app_theme.dart';
import '../providers/update_check_provider.dart';
import '../widgets/update_banner.dart';

/// The update state lives in the app-wide [UpdateCheckProvider] (shared with
/// the update banner on the dashboards); this State only keeps the
/// ScaffoldMessenger used to clear the banner on exit.
class UpdateCheckScreen extends StatefulWidget {
  const UpdateCheckScreen({super.key});

  @override
  State<UpdateCheckScreen> createState() => _UpdateCheckScreenState();
}

class _UpdateCheckScreenState extends State<UpdateCheckScreen> {
  UpdateCheckProvider get _updates => context.read<UpdateCheckProvider>();
  ScaffoldMessengerState? _scaffoldMessenger;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Store reference to ScaffoldMessenger for safe access in dispose
    _scaffoldMessenger = ScaffoldMessenger.of(context);
  }

  @override
  void dispose() {
    // Use stored reference instead of accessing context
    _scaffoldMessenger?.hideCurrentMaterialBanner();
    super.dispose();
  }

  Future<void> _load() async {
    await _updates.loadAppInfo();
    // Check for updates automatically on screen load
    await _checkForUpdates();
  }

  Future<void> _checkForUpdates() async {
    // A new version in Google Play / the App Store, then a code patch
    await _updates.checkStoreUpdate();
    final result = await _updates.checkForUpdates();
    if (result == null || !mounted) return;

    switch (result.outcome) {
      case UpdateOutcome.updateAvailable:
        _showUpdateAvailableBanner();
      case UpdateOutcome.upToDate:
        // "Up to date" only when the store has nothing newer either
        if (_updates.isStoreUpdateAvailable) {
          _showStoreUpdateBanner();
        } else {
          _showNoUpdateAvailableBanner();
        }
      case UpdateOutcome.restartRequired:
        // Downloaded before (for example automatically at launch)
        _showInstallationSuccessBanner();
      case UpdateOutcome.unavailable:
        _showErrorBanner(result.message ?? 'Updates are not available');
      case UpdateOutcome.error:
        _showErrorBanner(result.message ?? 'Update check failed');
      case UpdateOutcome.installed:
        break;
    }
  }

  Future<void> _restart() async {
    ScaffoldMessenger.of(context).hideCurrentMaterialBanner();
    await UpdateBanner.restart(context, _updates);
  }

  Future<void> _downloadAndInstallUpdate() async {
    final result = await _updates.downloadAndInstall();
    if (result == null || !mounted) return;

    if (result.outcome == UpdateOutcome.installed) {
      _showInstallationSuccessBanner();
    } else {
      _showErrorBanner(result.message ?? 'Update failed');
    }
  }

  Future<void> _startStoreUpdate() async {
    final message = await _updates.startStoreUpdate();
    if (message != null) _showErrorBanner(message);
  }

  void _showStoreUpdateBanner() {
    ScaffoldMessenger.of(context)
      ..hideCurrentMaterialBanner()
      ..showMaterialBanner(
        MaterialBanner(
          backgroundColor: ConstColors.primary.withValues(alpha: 0.35),
          content: Text(
            'A new version is on ${_updates.storeName}',
            style: getTextTheme().bodyMedium?.copyWith(
              color: ConstColors.textColor,
            ),
          ),
          leading: const Icon(
            Icons.system_update,
            color: ConstColors.primaryDeep,
          ),
          actions: [
            TextButton(
              onPressed: () =>
                  ScaffoldMessenger.of(context).hideCurrentMaterialBanner(),
              child: const Text('LATER'),
            ),
            TextButton(
              onPressed: _startStoreUpdate,
              child: const Text('UPDATE'),
            ),
          ],
        ),
      );
  }

  void _showNoUpdateAvailableBanner() {
    ScaffoldMessenger.of(context)
      ..hideCurrentMaterialBanner()
      ..showMaterialBanner(
        MaterialBanner(
          backgroundColor: ConstColors.successGreen.withValues(alpha: 0.15),
          content: Text(
            'Your app is up to date!',
            style: getTextTheme().bodyMedium?.copyWith(
              color: ConstColors.textColor,
            ),
          ),
          leading: const Icon(
            Icons.check_circle,
            color: ConstColors.successGreen,
          ),
          actions: [
            TextButton(
              onPressed: () =>
                  ScaffoldMessenger.of(context).hideCurrentMaterialBanner(),
              child: const Text('DISMISS'),
            ),
          ],
        ),
      );
  }

  void _showUpdateAvailableBanner() {
    ScaffoldMessenger.of(context)
      ..hideCurrentMaterialBanner()
      ..showMaterialBanner(
        MaterialBanner(
          backgroundColor: ConstColors.primary.withValues(alpha: 0.35),
          content: Text(
            'Update available: ${_updates.latestVersion}',
            style: getTextTheme().bodyMedium?.copyWith(
              color: ConstColors.textColor,
            ),
          ),
          leading: const Icon(
            Icons.system_update,
            color: ConstColors.primaryDeep,
          ),
          actions: [
            TextButton(
              onPressed: () =>
                  ScaffoldMessenger.of(context).hideCurrentMaterialBanner(),
              child: const Text('LATER'),
            ),
            TextButton(
              onPressed: _downloadAndInstallUpdate,
              child: const Text('UPDATE NOW'),
            ),
          ],
        ),
      );
  }

  void _showInstallationSuccessBanner() {
    ScaffoldMessenger.of(context)
      ..hideCurrentMaterialBanner()
      ..showMaterialBanner(
        MaterialBanner(
          backgroundColor: ConstColors.successGreen.withValues(alpha: 0.15),
          content: Text(
            'Update installed! Restart the app to apply the changes.',
            style: getTextTheme().bodyMedium?.copyWith(
              color: ConstColors.textColor,
            ),
          ),
          leading: const Icon(
            Icons.check_circle,
            color: ConstColors.successGreen,
          ),
          actions: [
            TextButton(
              onPressed: () =>
                  ScaffoldMessenger.of(context).hideCurrentMaterialBanner(),
              child: const Text('LATER'),
            ),
            TextButton(onPressed: _restart, child: const Text('RESTART')),
          ],
        ),
      );
  }

  void _showErrorBanner(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentMaterialBanner()
      ..showMaterialBanner(
        MaterialBanner(
          backgroundColor: ConstColors.errorRed.withValues(alpha: 0.12),
          content: Text(
            message,
            style: getTextTheme().bodyMedium?.copyWith(
              color: ConstColors.textColor,
            ),
          ),
          leading: const Icon(Icons.error, color: ConstColors.errorRed),
          actions: [
            TextButton(
              onPressed: () =>
                  ScaffoldMessenger.of(context).hideCurrentMaterialBanner(),
              child: const Text('DISMISS'),
            ),
          ],
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<UpdateCheckProvider>(
      builder: (context, updates, _) => _buildScreen(context, updates),
    );
  }

  Widget _buildScreen(BuildContext context, UpdateCheckProvider updates) {
    final theme = Theme.of(context);
    // A code patch to download
    final isPatchAvailable = updates.isUpdateAvailable;
    // Downloaded and waiting for the app to be restarted
    final restartRequired = updates.isRestartRequired;
    // A newer version in Google Play / the App Store (shown when no patch is
    // waiting to be restarted, which comes first)
    final isStoreUpdate = updates.isStoreUpdateAvailable && !restartRequired;
    // Something to do: the card, icon and button follow it
    final isUpdateAvailable = isPatchAvailable || isStoreUpdate;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Software Update',
          style: getTextTheme().titleLarge?.copyWith(
            color: ConstColors.textColor,
          ),
        ),
      ),
      body: Padding(
        padding: AppSpacing.screen,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Update status card
            NeuCard(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 20.h),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: 12.w,
                            vertical: 12.h,
                          ),
                          decoration: BoxDecoration(
                            color: isUpdateAvailable || restartRequired
                                ? ConstColors.primary.withValues(alpha: 0.35)
                                : ConstColors.successGreen.withValues(
                                    alpha: 0.2,
                                  ),
                            borderRadius: BorderRadius.circular(12.r),
                          ),
                          child: Icon(
                            isUpdateAvailable
                                ? Icons.system_update_alt
                                : restartRequired
                                ? Icons.restart_alt
                                : Icons.check_circle_outline,
                            size: 28.r,
                            color: isUpdateAvailable || restartRequired
                                ? ConstColors.primaryDeep
                                : ConstColors.successGreen,
                          ),
                        ),
                        SizedBox(width: 16.w),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                isUpdateAvailable
                                    ? 'Update Available'
                                    : restartRequired
                                    ? 'Update Installed'
                                    : 'App is Up to Date',
                                style: theme.textTheme.titleLarge?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: isUpdateAvailable || restartRequired
                                      ? ConstColors.primaryDeep
                                      : ConstColors.successGreen,
                                ),
                              ),
                              SizedBox(height: 4.h),
                              Text(
                                isStoreUpdate && !isPatchAvailable
                                    ? 'A new version is ready on ${updates.storeName}'
                                    : isUpdateAvailable
                                    ? 'A new update is ready to install'
                                    : restartRequired
                                    ? 'Restart the app to start using it'
                                    : 'You have the latest version installed',
                                style: theme.textTheme.bodyMedium,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (isUpdateAvailable && updates.isDownloading) ...[
                      SizedBox(height: 20.h),
                      Text(
                        'Downloading update...',
                        style: getTextTheme().bodyMedium,
                      ),
                      SizedBox(height: 8.h),
                      LinearProgressIndicator(
                        value: updates.downloadProgress,
                        backgroundColor: ConstColors.borderColor,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          theme.colorScheme.primary,
                        ),
                      ),
                      SizedBox(height: 4.h),
                      Text(
                        '${(updates.downloadProgress * 100).toInt()}%',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ],
                ),
              ),
            ),

            SizedBox(height: 24.h),

            // Version information
            Text(
              'VERSION INFORMATION',
              style: theme.textTheme.labelLarge?.copyWith(
                color: ConstColors.textColorLight,
                fontWeight: FontWeight.bold,
              ),
            ),
            SizedBox(height: 8.h),
            NeuCard(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 16.h),
                child: Column(
                  children: [
                    _buildInfoRow('Current version', updates.currentVersion),
                    // The patch running now; a downloaded one waits for restart
                    _buildInfoRow(
                      'Current patch',
                      updates.currentPatchNumber == null
                          ? 'None (original release)'
                          : updates.currentPatchNumber.toString(),
                    ),
                    if (updates.nextPatchNumber != null)
                      _buildInfoRow(
                        'After restart',
                        'Patch ${updates.nextPatchNumber}',
                      ),
                    if (isPatchAvailable)
                      _buildInfoRow('New patch', 'Ready to download'),
                    if (isStoreUpdate)
                      _buildInfoRow(
                        '${updates.storeName} version',
                        updates.storeVersionLabel.isEmpty
                            ? 'Newer version'
                            : updates.storeVersionLabel,
                      ),
                    _buildInfoRow('Update channel', updates.updateChannel),
                    _buildInfoRow('Last checked', updates.lastChecked),
                  ],
                ),
              ),
            ),

            const Spacer(),

            // Update button
            SizedBox(
              width: double.infinity,
              child: ConstantButton(
                text: restartRequired
                    ? 'RESTART APP'
                    : isPatchAvailable
                    ? 'INSTALL UPDATE'
                    : isStoreUpdate
                    ? 'UPDATE FROM ${updates.storeName.toUpperCase()}'
                    : 'CHECK FOR UPDATES',
                isLoading: updates.isChecking,
                onPressed: updates.isChecking || updates.isDownloading
                    ? null
                    : restartRequired
                    ? _restart
                    : isPatchAvailable
                    ? _downloadAndInstallUpdate
                    : isStoreUpdate
                    ? _startStoreUpdate
                    : _checkForUpdates,
                backgroundColor: ConstColors.primary,
                textColor: ConstColors.textColor,
              ),
            ),
            SizedBox(height: 16.h),
          ],
        ),
      ),
    );
  }

  Widget _buildInfoRow(String label, String value) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 8.0.h),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: getTextTheme().bodyMedium?.copyWith(
              color: ConstColors.textColorLight,
            ),
          ),
          Text(
            value,
            style: getTextTheme().bodyMedium?.copyWith(
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}
