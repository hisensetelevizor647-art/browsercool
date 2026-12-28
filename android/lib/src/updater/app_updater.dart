import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import '../config/app_config.dart';

class AppUpdateInfo {
  const AppUpdateInfo({
    required this.hasUpdate,
    required this.currentVersion,
    required this.latestVersion,
    required this.downloadUrl,
    required this.releaseNotes,
  });

  final bool hasUpdate;
  final String currentVersion;
  final String latestVersion;
  final String downloadUrl;
  final String releaseNotes;
}

class AppUpdater {
  static const MethodChannel _channel =
      MethodChannel('com.oleksandrcorp.olewser/installer');

  static int _compareSemver(String a, String b) {
    final List<int> pa = a
        .split('.')
        .map((String s) => int.tryParse(s.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0)
        .toList();
    final List<int> pb = b
        .split('.')
        .map((String s) => int.tryParse(s.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0)
        .toList();
    final int len = pa.length > pb.length ? pa.length : pb.length;
    for (int i = 0; i < len; i++) {
      final int va = i < pa.length ? pa[i] : 0;
      final int vb = i < pb.length ? pb[i] : 0;
      if (va != vb) {
        return va > vb ? 1 : -1;
      }
    }
    return 0;
  }

  static Future<AppUpdateInfo> checkLatestGithubRelease() async {
    const String current = AppConfig.appVersion;
    try {
      final Uri uri = Uri.parse(AppConfig.githubReleasesApiUrl);
      final http.Response res = await http.get(
        uri,
        headers: <String, String>{
          'Accept': 'application/vnd.github+json',
          'User-Agent': 'Olewser-Android/$current',
        },
      ).timeout(const Duration(seconds: 12));

      if (res.statusCode < 200 || res.statusCode >= 300) {
        return const AppUpdateInfo(
          hasUpdate: false,
          currentVersion: current,
          latestVersion: current,
          downloadUrl: AppConfig.directApkUrl,
          releaseNotes: '',
        );
      }

      final dynamic decoded = jsonDecode(res.body);
      if (decoded is! List) {
        return const AppUpdateInfo(
          hasUpdate: false,
          currentVersion: current,
          latestVersion: current,
          downloadUrl: AppConfig.directApkUrl,
          releaseNotes: '',
        );
      }

      final RegExp verRe = RegExp(r'v?(\d+\.\d+\.\d+)');
      for (final dynamic item in decoded) {
        if (item is! Map) continue;
        if (item['draft'] == true || item['prerelease'] == true) continue;

        final List<dynamic> assets =
            item['assets'] is List ? item['assets'] as List<dynamic> : <dynamic>[];
        Map<dynamic, dynamic>? apkAsset;
        for (final dynamic asset in assets) {
          if (asset is! Map) continue;
          final String name = (asset['name'] ?? '').toString().toLowerCase();
          if (name.endsWith('.apk')) {
            apkAsset = asset;
            break;
          }
        }
        if (apkAsset == null) continue;

        final String assetName = (apkAsset['name'] ?? '').toString();
        final String tagName = (item['tag_name'] ?? '').toString();
        final String downloadUrl = (apkAsset['browser_download_url'] ?? '').toString();
        final String notes = (item['body'] ?? '').toString().trim();

        String latestVersion = current;
        final Match? nameMatch = verRe.firstMatch(assetName);
        final Match? tagMatch = verRe.firstMatch(tagName);
        if (nameMatch != null) {
          latestVersion = nameMatch.group(1) ?? current;
        } else if (tagMatch != null) {
          latestVersion = tagMatch.group(1) ?? current;
        }

        final bool hasUpdate = _compareSemver(latestVersion, current) > 0;
        return AppUpdateInfo(
          hasUpdate: hasUpdate,
          currentVersion: current,
          latestVersion: latestVersion,
          downloadUrl: downloadUrl.isNotEmpty ? downloadUrl : AppConfig.directApkUrl,
          releaseNotes: notes,
        );
      }
    } catch (e) {
      debugPrint('Check GitHub release error: $e');
    }

    return const AppUpdateInfo(
      hasUpdate: false,
      currentVersion: current,
      latestVersion: current,
      downloadUrl: AppConfig.directApkUrl,
      releaseNotes: '',
    );
  }

  static Future<bool> installApk(String filePath) async {
    try {
      final bool? result = await _channel.invokeMethod<bool>('installApk', <String, dynamic>{
        'filePath': filePath,
      });
      return result ?? false;
    } catch (e) {
      debugPrint('Install APK error: $e');
      return false;
    }
  }

  static Future<String> downloadApk({
    required String downloadUrl,
    required void Function(double progress, int receivedBytes, int totalBytes) onProgress,
    required void Function(String error) onError,
  }) async {
    final http.Client client = http.Client();
    try {
      final Uri uri = Uri.parse(downloadUrl);
      final http.Request request = http.Request('GET', uri);
      request.headers['User-Agent'] = 'Olewser-Android/${AppConfig.appVersion}';
      final http.StreamedResponse response = await client.send(request);

      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception('Download failed with HTTP ${response.statusCode}');
      }

      final int totalBytes = response.contentLength ?? 0;
      int receivedBytes = 0;

      final Directory tempDir = Directory.systemTemp;
      final String filePath = '${tempDir.path}/olewser-update.apk';
      final File targetFile = File(filePath);
      if (await targetFile.exists()) {
        await targetFile.delete();
      }
      final IOSink sink = targetFile.openWrite();

      await for (final List<int> chunk in response.stream) {
        sink.add(chunk);
        receivedBytes += chunk.length;
        if (totalBytes > 0) {
          final double progress = receivedBytes / totalBytes;
          onProgress(progress, receivedBytes, totalBytes);
        } else {
          onProgress(0.5, receivedBytes, totalBytes);
        }
      }

      await sink.flush();
      await sink.close();
      return filePath;
    } catch (e) {
      onError(e.toString());
      rethrow;
    } finally {
      client.close();
    }
  }
}

class UpdateDownloadDialog extends StatefulWidget {
  const UpdateDownloadDialog({super.key, this.initialInfo});

  final AppUpdateInfo? initialInfo;

  @override
  State<UpdateDownloadDialog> createState() => _UpdateDownloadDialogState();
}

class _UpdateDownloadDialogState extends State<UpdateDownloadDialog> {
  AppUpdateInfo? _info;
  bool _isChecking = false;
  bool _isDownloading = false;
  double _progress = 0.0;
  int _receivedBytes = 0;
  int _totalBytes = 0;
  String? _downloadedFilePath;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _info = widget.initialInfo;
    if (_info == null) {
      _checkUpdate();
    }
  }

  Future<void> _checkUpdate() async {
    setState(() {
      _isChecking = true;
      _errorMessage = null;
    });
    final AppUpdateInfo info = await AppUpdater.checkLatestGithubRelease();
    if (!mounted) return;
    setState(() {
      _info = info;
      _isChecking = false;
    });
  }

  Future<void> _startDownload() async {
    final String url = (_info?.downloadUrl.isNotEmpty ?? false)
        ? _info!.downloadUrl
        : AppConfig.directApkUrl;
    setState(() {
      _isDownloading = true;
      _progress = 0.0;
      _receivedBytes = 0;
      _totalBytes = 0;
      _downloadedFilePath = null;
      _errorMessage = null;
    });

    try {
      final String path = await AppUpdater.downloadApk(
        downloadUrl: url,
        onProgress: (double progress, int received, int total) {
          if (mounted) {
            setState(() {
              _progress = progress;
              _receivedBytes = received;
              _totalBytes = total;
            });
          }
        },
        onError: (String err) {
          if (mounted) {
            setState(() {
              _errorMessage = err;
              _isDownloading = false;
            });
          }
        },
      );

      if (mounted) {
        setState(() {
          _isDownloading = false;
          _downloadedFilePath = path;
          _progress = 1.0;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = e.toString();
          _isDownloading = false;
        });
      }
    }
  }

  Future<void> _installDownloadedApk() async {
    if (_downloadedFilePath == null) {
      return;
    }
    final bool success = await AppUpdater.installApk(_downloadedFilePath!);
    if (!success && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Не вдалося запустити встановлення APK')),
      );
    }
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 MB';
    final double mb = bytes / (1024 * 1024);
    return '${mb.toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final bool hasUpdate = _info?.hasUpdate ?? false;

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      title: Row(
        children: <Widget>[
          Icon(Icons.system_update_rounded, color: colors.primary),
          const SizedBox(width: 10),
          const Expanded(
            child: Text(
              'Оновлення Olewser',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (_errorMessage != null)
            Container(
              padding: const EdgeInsets.all(10),
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                color: colors.errorContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                'Помилка: $_errorMessage',
                style: TextStyle(fontSize: 12, color: colors.onErrorContainer),
              ),
            ),
          if (_isChecking)
            Row(
              children: <Widget>[
                const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2.2),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text('Перевіряю оновлення на GitHub...'),
                ),
              ],
            )
          else if (!_isDownloading && _downloadedFilePath == null) ...<Widget>[
            if (hasUpdate) ...<Widget>[
              Text(
                'Доступна нова версія v${_info!.latestVersion} (поточна: v${_info!.currentVersion}).',
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
              if (_info!.releaseNotes.isNotEmpty) ...<Widget>[
                const SizedBox(height: 8),
                Container(
                  constraints: const BoxConstraints(maxHeight: 140),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: SingleChildScrollView(
                    child: Text(
                      _info!.releaseNotes,
                      style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
                    ),
                  ),
                ),
              ],
            ] else ...<Widget>[
              const Text(
                'Встановлено найновішу версію (v${AppConfig.appVersion}).',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              Text(
                'Ви можете повторно завантажити та перевстановити APK за потреби.',
                style: TextStyle(fontSize: 12.5, color: colors.onSurfaceVariant),
              ),
            ],
          ],
          if (_isDownloading) ...<Widget>[
            Text(
              'Завантаження оновлення... ${(_progress * 100).toInt()}%',
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 10),
            LinearProgressIndicator(
              value: _progress > 0 ? _progress : null,
              borderRadius: BorderRadius.circular(8),
            ),
            const SizedBox(height: 6),
            Text(
              '${_formatBytes(_receivedBytes)} / ${_formatBytes(_totalBytes)}',
              style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
            ),
          ],
          if (_downloadedFilePath != null) ...<Widget>[
            Row(
              children: <Widget>[
                const Icon(Icons.check_circle_rounded, color: Colors.green),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Оновлення успішно завантажено (${_formatBytes(_receivedBytes)})!',
                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'Натисніть кнопку, щоб оновити та перезапустити додаток.',
              style: TextStyle(fontSize: 13),
            ),
          ],
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Скасувати'),
        ),
        if (!_isChecking && !_isDownloading && _downloadedFilePath == null)
          FilledButton.icon(
            icon: const Icon(Icons.download_rounded),
            label: Text(hasUpdate ? 'Завантажити оновлення' : 'Перевстановити APK'),
            onPressed: _startDownload,
          ),
        if (_downloadedFilePath != null)
          FilledButton.icon(
            icon: const Icon(Icons.restart_alt_rounded),
            label: const Text('Оновити та перезапустити'),
            onPressed: _installDownloadedApk,
          ),
      ],
    );
  }
}
