import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

class UpdateService {
  static const String repoOwner = 'Tasadduque2004';
  static const String repoName = 'rakshak-ai';

  static Future<void> checkForUpdate(BuildContext context, {bool manual = false}) async {
    try {
      final info = await PackageInfo.fromPlatform();
      final current = info.version;
      final res = await http
          .get(Uri.parse('https://api.github.com/repos/$repoOwner/$repoName/releases/latest'))
          .timeout(const Duration(seconds: 8));

      if (res.statusCode != 200) {
        if (manual && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Abhi koi release available nahi hai.')),
          );
        }
        return;
      }

      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final tag = (data['tag_name'] ?? '').toString().replaceFirst(RegExp(r'^v'), '');
      final notes = (data['body'] ?? 'Naye safety features aur bug fixes.').toString();
      final assets = (data['assets'] as List?) ?? [];

      String? apkUrl;
      for (final a in assets) {
        final name = (a['name'] ?? '').toString().toLowerCase();
        if (name.endsWith('.apk')) {
          apkUrl = a['browser_download_url']?.toString();
          break;
        }
      }

      if (apkUrl == null || !_isNewer(tag, current)) {
        if (manual && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('App up-to-date hai (v$current)')),
          );
        }
        return;
      }

      if (context.mounted) {
        _showUpdateDialog(context, tag, notes, apkUrl);
      }
    } catch (_) {
      if (manual && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Update check nahi ho paya. Internet check karein.')),
        );
      }
    }
  }

  static bool _isNewer(String latest, String current) {
    final l = latest.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final c = current.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    for (int i = 0; i < 3; i++) {
      final lv = i < l.length ? l[i] : 0;
      final cv = i < c.length ? c[i] : 0;
      if (lv > cv) return true;
      if (lv < cv) return false;
    }
    return false;
  }

  static void _showUpdateDialog(BuildContext context, String version, String notes, String apkUrl) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        bool downloading = false;
        double progress = 0;
        String status = 'Naya version v$version available hai!';

        return StatefulBuilder(
          builder: (ctx, setState) => AlertDialog(
            title: Row(
              children: const [
                Icon(Icons.system_update, color: Colors.redAccent),
                SizedBox(width: 8),
                Text('Update Available'),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(status, style: const TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                Text(notes, maxLines: 5, overflow: TextOverflow.ellipsis),
                if (downloading) ...[
                  const SizedBox(height: 14),
                  LinearProgressIndicator(value: progress > 0 ? progress : null),
                  const SizedBox(height: 6),
                  Text('${(progress * 100).toStringAsFixed(0)}% downloaded'),
                ],
              ],
            ),
            actions: [
              if (!downloading)
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Baad Mein'),
                ),
              ElevatedButton(
                onPressed: downloading
                    ? null
                    : () async {
                        setState(() {
                          downloading = true;
                          status = 'GitHub se update download ho raha hai...';
                        });
                        try {
                          final req = http.Request('GET', Uri.parse(apkUrl));
                          final streamed = await req.send();
                          final total = streamed.contentLength ?? 0;
                          final dir = await getTemporaryDirectory();
                          final file = File('${dir.path}/rakshak_ai_v$version.apk');
                          final sink = file.openWrite();
                          int received = 0;
                          await for (final chunk in streamed.stream) {
                            sink.add(chunk);
                            received += chunk.length;
                            if (total > 0) {
                              setState(() => progress = received / total);
                            }
                          }
                          await sink.close();
                          if (ctx.mounted) Navigator.pop(ctx);
                          await OpenFilex.open(file.path);
                        } catch (e) {
                          setState(() {
                            downloading = false;
                            status = 'Download failed: $e';
                          });
                        }
                      },
                child: const Text('Update Now'),
              ),
            ],
          ),
        );
      },
    );
  }
}
