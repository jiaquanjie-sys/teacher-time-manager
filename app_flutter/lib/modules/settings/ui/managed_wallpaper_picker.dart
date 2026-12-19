import 'package:flutter/material.dart';
import 'package:teacher_time_manager/core/result/user_error.dart';
import 'dart:convert';
import 'dart:typed_data';
import 'package:teacher_time_manager/official/cloud_workspace.dart';
import 'package:teacher_time_manager/app/appearance_scope.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';

class ManagedWallpaperPicker extends StatefulWidget {
  const ManagedWallpaperPicker({super.key});
  @override
  State<ManagedWallpaperPicker> createState() => _ManagedWallpaperPickerState();
}

class _ManagedWallpaperPickerState extends State<ManagedWallpaperPicker> {
  CloudClient? client;
  List<dynamic> rows = [];
  bool loading = true, saving = false;
  String? error;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = CloudAccountScope.clientOf(context);
    if (client != next) {
      client = next;
      load();
    }
    if (next == null) loading = false;
  }

  Future<void> load() async {
    if (client == null) return;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final response = await client!.request('GET', '/v1/wallpapers');
      if (mounted) setState(() => rows = response['rows'] as List);
    } catch (e) {
      if (mounted) setState(() => error = userErrorMessage(e));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> select(String id) async {
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await AppearanceScope.of(context).useManagedWallpaper(client!, id);
    } catch (e) {
      if (mounted) setState(() => error = userErrorMessage(e));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('背景图片由管理员上传，选择后应用。'),
          if (loading) const LinearProgressIndicator(),
          if (error != null) Text(error!),
          if (!loading && rows.isEmpty) const Text('暂无可用背景图片'),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final row in rows)
              ManagedWallpaperCard(
                key: ValueKey('${client?.base}/${row['id']}'),
                client: client!,
                id: row['id'] as String,
                name: row['name'] as String,
                onApply: saving ? null : () => select(row['id'] as String),
              ),
            if (client != null)
              TextButton(
                  onPressed: loading || saving ? null : load,
                  child: const Text('刷新壁纸')),
          ]),
          if (saving) const Text('正在应用壁纸…'),
        ],
      );
}

/// Browsing and opening the preview request only the compressed thumbnail.
/// Full image download is owned exclusively by the explicit apply callback.
class ManagedWallpaperCard extends StatefulWidget {
  const ManagedWallpaperCard(
      {super.key,
      required this.client,
      required this.id,
      required this.name,
      required this.onApply});
  final CloudClient client;
  final String id, name;
  final Future<void> Function()? onApply;
  @override
  State<ManagedWallpaperCard> createState() => _ManagedWallpaperCardState();
}

class _ManagedWallpaperCardState extends State<ManagedWallpaperCard> {
  late Future<Uint8List> thumbnail = load();
  Future<Uint8List> load() async {
    final response = await widget.client
        .request('GET', '/v1/wallpapers/${widget.id}/thumbnail');
    return base64Decode(response['data'] as String);
  }

  Future<void> preview(Uint8List bytes) async {
    final apply = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
                title: Text(widget.name),
                content: SizedBox(
                    width: 480,
                    child: Image.memory(bytes, fit: BoxFit.contain)),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('关闭')),
                  FilledButton(
                      onPressed: widget.onApply == null
                          ? null
                          : () => Navigator.pop(context, true),
                      child: const Text('应用壁纸')),
                ]));
    if (apply == true && mounted) await widget.onApply?.call();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 200,
        child: Card(
            child: Padding(
                padding: const EdgeInsets.all(8),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  FutureBuilder<Uint8List>(
                      future: thumbnail,
                      builder: (context, snapshot) {
                        if (snapshot.hasError)
                          return SizedBox(
                              height: 108,
                              child: Center(
                                  child: TextButton(
                                      onPressed: () =>
                                          setState(() => thumbnail = load()),
                                      child: const Text('缩略图加载失败，重试'))));
                        if (!snapshot.hasData)
                          return const SizedBox(
                              height: 108,
                              child:
                                  Center(child: CircularProgressIndicator()));
                        return InkWell(
                            onTap: () => preview(snapshot.data!),
                            child: Image.memory(snapshot.data!,
                                height: 108, width: 184, fit: BoxFit.cover));
                      }),
                  Text(widget.name,
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                  TextButton(
                      onPressed: widget.onApply, child: const Text('应用壁纸')),
                ]))),
      );
}

