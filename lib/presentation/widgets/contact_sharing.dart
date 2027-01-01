import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/datasources/android_accounts_ds.dart';
import '../../domain/models/contact_model.dart';

typedef CardField = ({String key, String title, String value});
List<CardField> cardFields(AppContact c) => [
  (key: 'FN', title: 'Họ tên', value: c.displayName),
  for (final phone in c.phones)
    (
      key: AppContact.isMobile(phone) ? 'TEL;TYPE=CELL' : 'TEL',
      title: 'Điện thoại',
      value: phone,
    ),
  for (final email in c.emails) (key: 'EMAIL', title: 'Email', value: email),
  if (c.department?.trim().isNotEmpty == true)
    (key: 'ORG', title: 'Phòng ban', value: c.department!),
  if (c.jobTitle?.trim().isNotEmpty == true)
    (key: 'TITLE', title: 'Chức vụ', value: c.jobTitle!),
];
String vCard(List<CardField> fields) {
  String escape(String s) => s
      .replaceAll('\\', '\\\\')
      .replaceAll(RegExp(r'\r\n?|\n'), r'\n')
      .replaceAll(';', r'\;')
      .replaceAll(',', r'\,');
  final out = StringBuffer();
  void line(String s) {
    var size = 0;
    for (final rune in s.runes) {
      final bytes = rune < 128
          ? 1
          : rune < 2048
          ? 2
          : rune < 65536
          ? 3
          : 4;
      if (size + bytes > 75) {
        out.write('\r\n ');
        size = 1;
      }
      out.writeCharCode(rune);
      size += bytes;
    }
    out.write('\r\n');
  }

  line('BEGIN:VCARD');
  line('VERSION:3.0');
  line('N:;${escape(fields.first.value)};;;');
  for (final f in fields) {
    line('${f.key}:${escape(f.value)}');
  }
  line('END:VCARD');
  return out.toString();
}

Future<void> shareContact(BuildContext context, AppContact c) async {
  final fields = cardFields(c);
  final selection = {0, if (c.phones.isNotEmpty) 1};
  var file = true, busy = false, message = '';
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheet) => StatefulBuilder(
      builder: (ctx, update) {
        final chosen = [
          for (final (i, f) in fields.indexed)
            if (selection.contains(i)) f,
        ];
        final content = chosen.map((f) => f.value).join('\n');
        Future<void> share() async {
          if (busy) return;
          final box = ctx.findRenderObject() as RenderBox;
          final origin = box.localToGlobal(Offset.zero) & box.size;
          update(() {
            busy = true;
            message = '';
          });
          try {
            final result = await SharePlus.instance.share(
              ShareParams(
                sharePositionOrigin: origin,
                text: file ? null : content,
                files: file
                    ? [
                        XFile.fromData(
                          Uint8List.fromList(utf8.encode(vCard(chosen))),
                          mimeType: 'text/vcard',
                        ),
                      ]
                    : null,
                fileNameOverrides: file ? ['AppContact.vcf'] : null,
              ),
            );
            if (!ctx.mounted) return;
            if (result.status == ShareResultStatus.success) {
              Navigator.pop(ctx);
              return;
            }
            update(() {
              busy = false;
              message = result.status == ShareResultStatus.unavailable
                  ? 'Thiết bị không hỗ trợ. Bạn có thể chép nội dung.'
                  : '';
            });
          } catch (_) {
            if (ctx.mounted) {
              update(() {
                busy = false;
                message = 'Không mở được bảng chia sẻ. Hãy chép nội dung.';
              });
            }
          }
        }

        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Đóng'),
                    ),
                    const Flexible(
                      child: Text(
                        'Chia sẻ liên hệ',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                    TextButton(
                      onPressed: busy ? null : share,
                      child: const Text('Chia sẻ'),
                    ),
                  ],
                ),
                for (final (i, f) in fields.indexed)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(f.value),
                    subtitle: Text(f.title),
                    value: selection.contains(i),
                    onChanged: i == 0 || busy
                        ? null
                        : (v) => update(() {
                            if (v == true) {
                              selection.add(i);
                            } else {
                              selection.remove(i);
                            }
                          }),
                  ),
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: true, label: Text('Danh bạ (.vcf)')),
                    ButtonSegment(value: false, label: Text('Văn bản')),
                  ],
                  selected: {file},
                  onSelectionChanged: busy
                      ? null
                      : (s) => update(() => file = s.first),
                ),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(content),
                ),
                TextButton.icon(
                  icon: const Icon(Icons.copy),
                  label: const Text('Chép nội dung'),
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: content));
                    if (ctx.mounted) {
                      update(() => message = 'Đã chép các mục đã chọn');
                    }
                  },
                ),
                if (message.isNotEmpty) Text(message),
              ],
            ),
          ),
        );
      },
    ),
  );
}

enum ExtraApp {
  telegram('Telegram', 'org.telegram.messenger', 'tg', Colors.blue),
  teams('Microsoft Teams', 'com.microsoft.teams', 'msteams', Colors.indigo),
  signal('Signal', 'org.thoughtcrime.securesms', 'sgnl', Colors.blueAccent),
  viber('Viber', 'com.viber.voip', 'viber', Colors.deepPurple),
  messenger('Messenger', 'com.facebook.orca', 'fb-messenger', Colors.blue),
  line('LINE', 'jp.naver.line.android', 'line', Colors.green);

  const ExtraApp(this.title, this.pkg, this.scheme, this.color);
  final String title, pkg, scheme;
  final Color color;
}

class ConnectedApps extends StatefulWidget {
  const ConnectedApps(this.person, {super.key});
  final AppContact person;
  @override
  State<ConnectedApps> createState() => _ConnectedAppsState();
}

class _ConnectedAppsState extends State<ConnectedApps>
    with WidgetsBindingObserver {
  static Future<List<ExtraApp>>? cache;
  late Future<List<ExtraApp>> available;
  static Future<List<ExtraApp>> check() async {
    if (!Platform.isAndroid && !Platform.isIOS) return [];
    final installed = await Future.wait(
      ExtraApp.values.map((app) async {
        try {
          return Platform.isAndroid
              ? await AndroidAccountsBridge.instance.isPackageInstalled(app.pkg)
              : await canLaunchUrl(Uri.parse('${app.scheme}://'));
        } catch (_) {
          return false;
        }
      }),
    );
    return [
      for (final app in ExtraApp.values)
        if (installed[app.index]) app,
    ];
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    available = cache ??= check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) cache = null;
    if (state == AppLifecycleState.resumed) {
      setState(() => available = cache ??= check());
    }
  }

  String? target(ExtraApp app) {
    final p = widget.person;
    if (app == ExtraApp.teams) return p.email;
    if (app == ExtraApp.line || app == ExtraApp.messenger) {
      final prefix = app == ExtraApp.line
          ? 'https://line.me/ti/p/'
          : 'https://m.me/';
      return p.profiles.where((link) => link.startsWith(prefix)).firstOrNull;
    }
    return p.phoneNumber;
  }

  Future<void> open(ExtraApp app, String value) async {
    try {
      final uri = switch (app) {
        ExtraApp.telegram => Uri.parse(
          'tg://resolve?phone=${AppContact.phoneKey(value)}',
        ),
        ExtraApp.teams => Uri.https('teams.microsoft.com', '/l/chat/0/0', {
          'users': value,
        }),
        ExtraApp.messenger || ExtraApp.line => Uri.parse(value),
        _ => null,
      };
      if (uri != null &&
          await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        return;
      }
      await Clipboard.setData(ClipboardData(text: value));
      final opened = Platform.isAndroid
          ? await AndroidAccountsBridge.instance.launchPackage(app.pkg)
          : await launchUrl(
              Uri.parse('${app.scheme}://'),
              mode: LaunchMode.externalApplication,
            );
      if (opened) return;
    } catch (_) {}
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Không mở được ${app.title}')));
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<ExtraApp>>(
    future: available,
    builder: (ctx, snap) {
      final apps = (snap.data ?? <ExtraApp>[])
          .where((a) => target(a) != null)
          .toList();
      if (apps.isEmpty) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 18, bottom: 6),
            child: Text(
              'Các ứng dụng có thể kết nối',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          for (final a in apps)
            Material(
              color: Colors.transparent,
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(
                  backgroundColor: a.color,
                  foregroundColor: Colors.white,
                  child: Text(a.title[0]),
                ),
                title: Text(a.title),
                subtitle: a == ExtraApp.signal || a == ExtraApp.viber
                    ? const Text('Mở ứng dụng và chép số')
                    : null,
                trailing: const Icon(Icons.chevron_right),
                onTap: () => open(a, target(a)!),
              ),
            ),
        ],
      );
    },
  );
}
