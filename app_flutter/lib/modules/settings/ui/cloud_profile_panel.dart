import 'package:flutter/material.dart';
import 'package:teacher_time_manager/core/result/user_error.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';
import 'package:teacher_time_manager/data/remote/remembered_login.dart';

class CloudProfilePanel extends StatefulWidget {
  const CloudProfilePanel(
      {super.key,
      required this.client,
      this.initial,
      this.onSaved,
      this.completion = false,
      this.emailOnly = false,
      this.onCancel,
      this.rememberedLogin});
  final CloudClient client;
  final Map<String, dynamic>? initial;
  final ValueChanged<Map<String, dynamic>>? onSaved;
  final bool completion;
  final bool emailOnly;
  final VoidCallback? onCancel;
  final RememberedLogin? rememberedLogin;
  @override
  State<CloudProfilePanel> createState() => _CloudProfilePanelState();
}

class _CloudProfilePanelState extends State<CloudProfilePanel> {
  final phone = TextEditingController(),
      name = TextEditingController(),
      email = TextEditingController(),
      password = TextEditingController();
  bool busy = true;
  String? message;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final profile =
          widget.initial ?? await widget.client.request('GET', '/v1/profile');
      if (!mounted) return;
      phone.text = profile['phone'] as String? ?? '';
      name.text = profile['realName'] as String? ?? '';
      email.text = profile['email'] as String? ?? '';
    } catch (e) {
      if (mounted) message = userErrorMessage(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> save() async {
    if (busy) return;
    if (widget.emailOnly && email.text.trim().isEmpty) {
      setState(() => message = '请输入要绑定的邮箱');
      return;
    }
    setState(() {
      busy = true;
      message = null;
    });
    try {
      final profile = await widget.client.request('PUT', '/v1/profile', {
        'phone': phone.text,
        'realName': name.text,
        'email': email.text,
        'password': password.text
      });
      var savedLogin = true;
      try {
        final store = widget.rememberedLogin ??
            RememberedLogin(widget.client.base.origin);
        if (await store.read() != null)
          await store.save(profile['phone'] as String, password.text);
      } catch (_) {
        savedLogin = false;
      }
      if (!mounted) return;
      password.clear();
      setState(() => message = savedLogin
          ? '账号资料已保存，可用手机号、姓名或绑定邮箱登录；同名时请用手机号或邮箱'
          : '账号资料已保存，但记住账号未能更新；下次请用手机号手动登录');
      widget.onSaved?.call(profile);
    } catch (e) {
      if (mounted) setState(() => message = userErrorMessage(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    phone.dispose();
    name.dispose();
    email.dispose();
    password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
                widget.emailOnly
                    ? '绑定后可使用邮箱登录'
                    : widget.completion
                        ? '请补全手机号和真实姓名，原有资料继续保留在此账号'
                        : '账号资料',
                style: Theme.of(context).textTheme.titleMedium),
            if (!widget.emailOnly)
              TextField(
                  controller: phone,
                  enabled: !busy,
                  maxLength: 20,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(labelText: '手机号（必填）')),
            if (!widget.emailOnly)
              TextField(
                  controller: name,
                  enabled: !busy,
                  maxLength: 40,
                  decoration: const InputDecoration(labelText: '真实姓名（资料标签）')),
            TextField(
                controller: email,
                enabled: !busy,
                maxLength: 254,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: '绑定邮箱（选填，可用于登录）')),
            TextField(
                controller: password,
                enabled: !busy,
                obscureText: true,
                decoration: const InputDecoration(labelText: '当前密码（保存时验证）'),
                onSubmitted: (_) => save()),
            if (message != null) SelectableText(message!),
            Wrap(spacing: 12, children: [
              FilledButton(
                  onPressed: busy ? null : save,
                  child: Text(busy
                      ? '处理中…'
                      : widget.completion
                          ? '保存并进入'
                          : '保存账号资料')),
              if (widget.onCancel != null)
                TextButton(
                    onPressed: busy ? null : widget.onCancel,
                    child: const Text('退出账号'))
            ]),
          ]);
}
