import 'package:flutter/cupertino.dart';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_contacts/flutter_contacts.dart' as fc;

import '../../domain/models/contact_model.dart';
import '../../core/utils/ott_launcher.dart';
import '../../data/datasources/android_accounts_ds.dart';
import '../controllers/contact_controller.dart';
import 'contact_avatar.dart';

typedef Hit = ({AppContact person, String phone, int rank});
List<Hit> dialMatches(
  Iterable<AppContact> people,
  String input,
  bool Function(String) vip,
) {
  if (input.isEmpty || input.contains(RegExp('[*#]'))) return [];
  final q = input.replaceFirst('+', '');
  if (q.isEmpty) return [];
  final buckets = List.generate(12, (_) => <Hit>[]);
  for (final p in people) {
    var best = 99;
    var phone = p.phoneNumber;
    for (var i = 0; i < p.phones.length; i++) {
      final n = p.dialKeys[i];
      final local = input.startsWith('+') ? n : p.localDialKeys[i];
      final rank = n == q || local == q
          ? 0
          : input.startsWith('+')
          ? (n.startsWith(q) ? 1 : 99)
          : n.startsWith(q) || local.startsWith(q)
          ? 1
          : n.endsWith(q)
          ? 2
          : n.contains(q) || local.contains(q)
          ? 3
          : 99;
      if (rank < best) {
        best = rank;
        phone = p.phones[i];
      }
    }
    if (best == 99 && !input.startsWith('+')) {
      best = p.initialKeys.startsWith(q)
          ? 4
          : p.nameKeys.contains(q)
          ? 5
          : 99;
    }
    if (best == 99 || phone == null) continue;
    buckets[best * 2 + (vip(p.id) ? 0 : 1)].add((
      person: p,
      phone: phone,
      rank: best,
    ));
  }
  return buckets.expand((b) => b).toList(growable: false);
}

class DialPad extends StatefulWidget {
  const DialPad(this.ctrl, {super.key});
  final ContactController ctrl;
  @override
  State<DialPad> createState() => _DialPadState();
}

class _DialPadState extends State<DialPad> {
  final number = TextEditingController();
  String get value => number.text;
  List<Hit> hits = [];
  String previous = '';
  TextSpan _highlight(Hit hit, String input, Color color) {
    if (hit.rank >= 4) return TextSpan(text: '${hit.phone} · T9');
    final i = hit.person.phones.indexOf(hit.phone);
    final local = hit.person.localDialKeys[i];
    final number = local.contains(input) ? local : '+${hit.person.dialKeys[i]}';
    final start = number.indexOf(input);
    if (start < 0) return TextSpan(text: hit.phone);
    return TextSpan(
      children: [
        TextSpan(text: number.substring(0, start)),
        TextSpan(
          text: input,
          style: TextStyle(color: color, fontWeight: FontWeight.bold),
        ),
        TextSpan(text: number.substring(start + input.length)),
      ],
    );
  }

  @override
  void initState() {
    super.initState();
    widget.ctrl.addListener(reset);
  }

  @override
  void dispose() {
    widget.ctrl.removeListener(reset);
    number.dispose();
    super.dispose();
  }

  void reset() {
    previous = '';
    refresh();
  }

  void refresh() => setState(() {
    final narrow =
        previous.isNotEmpty && previous != '+' && value.startsWith(previous);
    hits = dialMatches(
      narrow ? hits.map((h) => h.person) : widget.ctrl.allContacts,
      value,
      widget.ctrl.isFavorite,
    );
    previous = value;
  });
  void change(String s) {
    if (s.length > 16 || !RegExp(r'^\+?[0-9*#]*$').hasMatch(s)) return;
    number.value = TextEditingValue(
      text: s,
      selection: TextSelection.collapsed(offset: s.length),
    );
    refresh();
  }

  Future<void> call(String n) async {
    try {
      if (await OttLauncher.callPhone(n, simIndex: widget.ctrl.defaultSimIndex, direct: widget.ctrl.directCallEnabled)) return;
    } catch (_) {}
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Không mở được trình gọi điện')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final valid = RegExp(r'^\+?\d{3,15}$').hasMatch(value);
    const keys = '123456789*0#';
    const letters = [
      '',
      'ABC',
      'DEF',
      'GHI',
      'JKL',
      'MNO',
      'PQRS',
      'TUV',
      'WXYZ',
      '',
      '+',
      '',
    ];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Bàn phím T9'),
        actions: [
          TextButton(onPressed: () => change(''), child: const Text('Xóa hết')),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: LayoutBuilder(
              builder: (context, box) {
                final size = (box.maxHeight * .097).clamp(44.0, 76.0);
                final compact = box.maxHeight < 480;
                final contents = Column(
                  children: [
                    TextField(
                      controller: number,
                      keyboardType: TextInputType.none,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 25),
                      decoration: const InputDecoration(
                        hintText: 'Nhập số hoặc T9',
                        border: InputBorder.none,
                      ),
                      inputFormatters: [
                        TextInputFormatter.withFunction((old, next) {
                          final s = next.text.replaceAll(
                            RegExp(r'[\s().-]'),
                            '',
                          );
                          return RegExp(r'^\+?[0-9*#]{0,15}$').hasMatch(s)
                              ? TextEditingValue(
                                  text: s,
                                  selection: TextSelection.collapsed(
                                    offset: s.length,
                                  ),
                                )
                              : old;
                        }),
                      ],
                      onChanged: (_) => refresh(),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        Flexible(
                          child: Text(
                            value.isEmpty
                                ? 'Tìm theo tên, viết tắt hoặc số'
                                : '${hits.length} liên hệ',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (valid)
                          TextButton(
                            onPressed: () async {
                              final done = await addPerson(
                                context,
                                widget.ctrl,
                                value,
                              );
                              if (done && context.mounted) {
                                Navigator.pop(context);
                              }
                            },
                            child: const Text('＋ Thêm liên hệ'),
                          ),
                      ],
                    ),
                    Expanded(
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 280),
                          child: ListView.builder(
                            key: ValueKey(value),
                            itemExtent: 56,
                            itemCount: hits.length,
                            itemBuilder: (ctx, i) {
                              final h = hits[i];
                              return ListTile(
                                dense: true,
                                leading: ContactAvatar(
                                  contact: h.person,
                                  radius: 18,
                                ),
                                title: Text(
                                  h.person.displayName +
                                      (widget.ctrl.isFavorite(h.person.id)
                                          ? ' ★'
                                          : ''),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: Text.rich(
                                  _highlight(
                                    h,
                                    value,
                                    Theme.of(ctx).colorScheme.primary,
                                  ),
                                  maxLines: 1,
                                ),
                                onTap: () => Navigator.pop(context, h.person),
                                trailing: IconButton(
                                  tooltip: 'Gọi ${h.person.displayName}',
                                  icon: const Icon(
                                    Icons.phone,
                                    color: Colors.green,
                                  ),
                                  onPressed: () => call(h.phone),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                    for (var row = 0; row < 4; row++)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            for (final i in [row * 3, row * 3 + 1, row * 3 + 2])
                              Material(
                                color: Theme.of(context)
                                    .colorScheme
                                    .surfaceContainerHighest,
                                shape: const CircleBorder(),
                                child: InkWell(
                                  customBorder: const CircleBorder(),
                                  onTap: () => change(value + keys[i]),
                                  onLongPress: i == 10
                                      ? () => change('+')
                                      : null,
                                  child: SizedBox.square(
                                    dimension: size,
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            keys[i],
                                            style: const TextStyle(
                                              fontSize: 26,
                                            ),
                                          ),
                                          Text(
                                            letters[i],
                                            style: const TextStyle(
                                              fontSize: 10,
                                              letterSpacing: 1,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          SizedBox.square(
                            dimension: size,
                            child: Center(
                              child: valid
                                  ? CupertinoButton(
                                      padding: EdgeInsets.zero,
                                      onPressed: () async {
                                        final done = await addPerson(
                                          context,
                                          widget.ctrl,
                                          value,
                                        );
                                        if (done && context.mounted) {
                                          Navigator.pop(context);
                                        }
                                      },
                                      child: const Text(
                                        '+ Lưu',
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    )
                                  : CupertinoButton(
                                      padding: EdgeInsets.zero,
                                      onPressed: value.isEmpty
                                          ? () => change('+')
                                          : null,
                                      child: Icon(
                                        CupertinoIcons.add,
                                        size: 24,
                                        color: value.isEmpty
                                            ? CupertinoColors.activeBlue
                                            : CupertinoColors.tertiaryLabel,
                                      ),
                                    ),
                            ),
                          ),
                          SizedBox.square(
                            dimension: size,
                            child: GestureDetector(
                              onLongPress: valid
                                  ? () => OttLauncher.showSimPickerAndCall(
                                        context,
                                        value,
                                      )
                                  : null,
                              child: CupertinoButton(
                                padding: EdgeInsets.zero,
                                borderRadius: BorderRadius.circular(size / 2),
                                color: valid
                                    ? const Color(0xFF34C759)
                                    : CupertinoColors.systemGrey4,
                                onPressed: valid ? () => call(value) : null,
                                child: const Icon(
                                  CupertinoIcons.phone_fill,
                                  color: Colors.white,
                                  size: 28,
                                ),
                              ),
                            ),
                          ),
                          SizedBox.square(
                            dimension: size,
                            child: Center(
                              child: CupertinoButton(
                                padding: EdgeInsets.zero,
                                onPressed: value.isEmpty
                                    ? null
                                    : () => change(
                                        value.substring(0, value.length - 1),
                                      ),
                                child: Icon(
                                  CupertinoIcons.delete_left_fill,
                                  size: 22,
                                  color: value.isEmpty
                                      ? CupertinoColors.tertiaryLabel
                                      : Theme.of(context).colorScheme.onSurface,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                  ],
                );
                return compact
                    ? SingleChildScrollView(
                        child: SizedBox(height: 490, child: contents),
                      )
                    : contents;
              },
            ),
          ),
        ),
      ),
    );
  }
}

Future<bool> addPerson(
  BuildContext context,
  ContactController ctrl, [
  String number = '',
]) async {
  final fields = ['', number, ''];
  final session = ctrl.session;
  final deviceAccountsMap = <String, DeviceAccount>{};
  final choices = <String, String>{};

  for (final acc in [
    ...ctrl.deviceGoogleAccounts,
    ...ctrl.deviceMicrosoftAccounts,
  ]) {
    final key = 'dev:${acc.type}:${acc.name}';
    if (deviceAccountsMap.containsKey(key)) continue;
    deviceAccountsMap[key] = acc;
    final prefix =
        acc.kind == AccountKind.google ? 'Google' : 'Microsoft 365';
    choices[key] = '$prefix · ${acc.name} (${acc.contactCount})';
  }
  if (session.isGoogleSignedIn && !session.googleDemoMode) {
    choices['google'] = 'Google Cloud · ${session.googleEmail}';
  }
  if (session.isMicrosoftSignedIn && !session.microsoftDemoMode) {
    choices['microsoft'] = 'Microsoft Cloud · ${session.microsoftEmail}';
  }
  choices['local'] = 'Trên máy · AppContact';
  if (Platform.isAndroid || Platform.isIOS || Platform.isMacOS) {
    choices['system'] = 'Danh bạ hệ thống · Chọn nơi lưu';
  }

  final savedKey = ctrl.lastSaveAccountKey;
  var target = (savedKey != null && choices.containsKey(savedKey))
      ? savedKey
      : (deviceAccountsMap.isNotEmpty
          ? deviceAccountsMap.keys.first
          : 'local');
  var busy = false, error = '', approved = '';
  final result = await showModalBottomSheet<bool>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    isDismissible: false,
    enableDrag: false,
    builder: (sheet) => StatefulBuilder(
      builder: (ctx, update) {
        Future<void> save() async {
          if (busy) return;
          final n = fields[0].trim(),
              ph = fields[1].replaceAll(RegExp(r'[\s().-]'), ''),
              mail = fields[2].trim();
          void fail(String reason) => update(() {
            error = reason;
            busy = false;
          });
          if (n.isEmpty || !RegExp(r'^\+?\d{3,15}$').hasMatch(ph)) {
            return fail('Nhập tên và số điện thoại hợp lệ.');
          }
          if (mail.isNotEmpty &&
              !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(mail)) {
            return fail('Kiểm tra địa chỉ email.');
          }
          final duplicate = ctrl.allContacts
              .where((c) => c.dialKeys.contains(AppContact.phoneKey(ph)))
              .firstOrNull;
          if (duplicate != null && approved != ph) {
            approved = ph;
            return fail(
              'Số đã có ở ${duplicate.displayName}. Bấm Lưu lần nữa nếu dùng chung số.',
            );
          }
          FocusScope.of(ctx).unfocus();
          update(() {
            busy = true;
            error = '';
          });
          var message = 'Đã lưu vào ${choices[target]!}';
          try {
            await ctrl.setLastSaveAccountKey(target);
            if (target.startsWith('dev:')) {
              final acc = deviceAccountsMap[target]!;
              final ok = await ctrl.createDeviceAccountContact(
                account: acc,
                name: n,
                phone: ph,
                email: mail,
              );
              if (!ok) {
                if (ctx.mounted) {
                  fail('Chưa ghi được vào tài khoản ${acc.name}. Kiểm tra quyền Danh bạ.');
                }
                return;
              }
              message = 'Đã lưu vào ${acc.name}';
            } else if (target == 'system') {
              final id = await fc.FlutterContacts.native.showCreator(
                contact: fc.Contact(
                  name: fc.Name(first: n),
                  phones: [fc.Phone(number: ph)],
                  emails: [if (mail.isNotEmpty) fc.Email(address: mail)],
                ),
              );
              if (id == null) {
                if (ctx.mounted) {
                  fail('Chưa xác nhận lưu. Kiểm tra danh bạ hệ thống.');
                }
                return;
              }
              message = 'Đã lưu vào danh bạ hệ thống';
              ctrl.syncNow(silent: true);
            } else {
              final cached = await ctrl.createContact(
                target,
                target == 'google'
                    ? session.googleEmail!
                    : session.microsoftEmail ?? '',
                n,
                ph,
                mail,
              );
              if (!cached) {
                message = 'Đã lưu trên tài khoản. Hãy đồng bộ lại.';
                ctrl.syncNow(silent: true);
              }
            }
            if (ctx.mounted) {
              Navigator.pop(ctx, true);
              ScaffoldMessenger.of(context)
                  .showSnackBar(SnackBar(content: Text(message)));
            }
          } catch (_) {
            if (ctx.mounted) {
              fail(
                'Chưa xác nhận được kết quả. Kiểm tra tài khoản, quyền ghi và danh bạ trước khi thử lại.',
              );
            }
          }
        }

        return PopScope(
          canPop: !busy,
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              18,
              10,
              18,
              MediaQuery.viewInsetsOf(ctx).bottom + 24,
            ),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      TextButton(
                        onPressed: busy ? null : () => Navigator.pop(ctx),
                        child: const Text('Hủy'),
                      ),
                      const Flexible(
                        child: Text(
                          'Liên hệ mới',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                      TextButton(
                        onPressed: busy ? null : save,
                        child: const Text('Lưu'),
                      ),
                    ],
                  ),
                  for (final item in [
                    (0, 'Họ và tên', TextInputType.name),
                    (1, 'Số điện thoại', TextInputType.phone),
                    (2, 'Email (tùy chọn)', TextInputType.emailAddress),
                  ])
                    TextFormField(
                      initialValue: fields[item.$1],
                      onChanged: (v) => fields[item.$1] = v,
                      enabled: !busy,
                      keyboardType: item.$3,
                      decoration: InputDecoration(labelText: item.$2),
                    ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    initialValue: target,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Lưu vào'),
                    items: [
                      for (final e in choices.entries)
                        DropdownMenuItem(
                          value: e.key,
                          child: Text(e.value, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: busy
                        ? null
                        : (v) => update(() {
                            target = v!;
                            error = '';
                          }),
                  ),
                  const SizedBox(height: 10),
                  Text(switch (target) {
                    'local' => 'Chỉ lưu trong AppContact trên máy này. Gỡ ứng dụng sẽ mất dữ liệu này.',
                    'system' => 'Chọn tài khoản hoặc bộ nhớ máy trong danh bạ hệ thống nếu được hỗ trợ.',
                    _ => 'Cấp quyền ghi danh bạ cá nhân cho đúng tài khoản đã chọn.',
                  }),
                  if (busy) const LinearProgressIndicator(),
                  if (error.isNotEmpty)
                    Text(
                      error,
                      style: TextStyle(color: Theme.of(ctx).colorScheme.error),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
  return result == true;
}
