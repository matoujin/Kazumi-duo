import 'package:flutter/material.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/bean/settings/settings_list.dart';
import 'package:kazumi/request/apis/danmaku_api.dart';
import 'package:kazumi/request/config/api_endpoints.dart';
import 'package:kazumi/request/config/danmaku_server_config.dart';
import 'package:kazumi/services/storage/storage.dart';

class DanmakuServerTile extends StatefulWidget {
  const DanmakuServerTile({super.key});

  @override
  State<DanmakuServerTile> createState() => _DanmakuServerTileState();
}

class _DanmakuServerTileState extends State<DanmakuServerTile> {
  late final _settingsChanges = GStorage.watchSettings([
    SettingsKeys.danmakuApiUrl,
    SettingsKeys.dandanApiAppId,
    SettingsKeys.dandanApiAppSecret,
  ]);

  String _describeServer(DanmakuServerSettings settings) {
    if (settings.isCustomServer) {
      final authLabel = settings.hasRuntimeCredentials ? ' · 已配置凭证' : '';
      return '自定义（${settings.apiUrl}$authLabel）';
    }
    if (settings.hasCredentials) {
      return settings.hasRuntimeCredentials
          ? '弹弹play 官方（已配置自定义凭证）'
          : '弹弹play 官方（已内置凭证）';
    }
    return '弹弹play 官方（未配置凭证，点击设置）';
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<void>(
      stream: _settingsChanges,
      builder: (context, _) {
        final settings = DanmakuServerConfig.current();
        return SettingsTile(
          leading: Icons.dns_rounded,
          title: const Text('弹幕服务器与凭证'),
          description: Text(_describeServer(settings)),
          onPressed: (ctx) => showDanmakuServerDialog(ctx),
        );
      },
    );
  }
}

Future<void> showDanmakuServerDialog(BuildContext context) {
  return KazumiDialog.show<void>(
    context: context,
    builder: (_) => const _DanmakuServerDialog(),
  );
}

class _DanmakuServerDialog extends StatefulWidget {
  const _DanmakuServerDialog();

  @override
  State<_DanmakuServerDialog> createState() => _DanmakuServerDialogState();
}

class _DanmakuServerDialogState extends State<_DanmakuServerDialog> {
  late final TextEditingController _urlController;
  late final TextEditingController _appIdController;
  late final TextEditingController _appSecretController;

  bool _obscureSecret = true;
  bool _testing = false;
  bool _saving = false;
  String? _error;
  String? _testStatus;
  bool _testSucceeded = false;

  @override
  void initState() {
    super.initState();
    final current = DanmakuServerConfig.current();
    _urlController = TextEditingController(text: current.apiUrl);
    _appIdController = TextEditingController(text: current.appId);
    _appSecretController = TextEditingController(text: current.appSecret);
  }

  @override
  void dispose() {
    _urlController.dispose();
    _appIdController.dispose();
    _appSecretController.dispose();
    super.dispose();
  }

  void _clearFeedback() {
    if (_error != null || _testStatus != null) {
      setState(() {
        _error = null;
        _testStatus = null;
        _testSucceeded = false;
      });
    }
  }

  Future<void> _testConnection() async {
    if (_testing || _saving) return;
    late final DanmakuServerSettings candidate;
    try {
      candidate = DanmakuServerConfig.validate(
        apiUrl: _urlController.text,
        appId: _appIdController.text,
        appSecret: _appSecretController.text,
      );
    } on FormatException catch (e) {
      setState(() {
        _error = e.message;
        _testStatus = null;
        _testSucceeded = false;
      });
      return;
    }

    if (candidate.isMissingDefaultCredentials) {
      setState(() {
        _error = '当前使用弹弹play官方地址，请先填写 AppId 和 AppSecret，或改填自定义弹幕服务器地址';
        _testStatus = null;
        _testSucceeded = false;
      });
      return;
    }

    setState(() {
      _testing = true;
      _error = null;
      _testStatus = null;
      _testSucceeded = false;
    });

    try {
      final response = await DanmakuApi.searchAnimes(
        '进击的巨人',
        serverSettings: candidate,
      );
      if (!mounted) return;
      setState(() {
        _testing = false;
        _testSucceeded = true;
        _testStatus = '连接成功（检索到 ${response.animes.length} 条结果）';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _testing = false;
        _testSucceeded = false;
        _testStatus = '连接失败：$e';
      });
    }
  }

  Future<void> _save() async {
    if (_saving || _testing) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final saved = await DanmakuServerConfig.save(
        apiUrl: _urlController.text,
        appId: _appIdController.text,
        appSecret: _appSecretController.text,
      );
      if (!mounted) return;
      KazumiDialog.dismiss(context: context);
      final isDefault = !saved.isCustomServer && !saved.hasRuntimeCredentials;
      KazumiDialog.showToast(
        message: isDefault ? '已恢复默认弹幕服务器设置' : '已保存弹幕服务器设置',
      );
    } on FormatException catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = '保存失败，请重试';
      });
    }
  }

  Future<void> _resetToDefault() async {
    if (_saving || _testing) return;
    _urlController.clear();
    _appIdController.clear();
    _appSecretController.clear();
    _clearFeedback();
    await _save();
  }

  InputDecoration _fieldDecoration(
    BuildContext context, {
    required String label,
    String? hint,
    String? helper,
    Widget? suffixIcon,
  }) {
    final colors = Theme.of(context).colorScheme;
    return InputDecoration(
      labelText: label,
      hintText: hint,
      helperText: helper,
      helperMaxLines: 2,
      filled: true,
      fillColor: colors.surfaceContainerHighest.withValues(alpha: 0.45),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: colors.outlineVariant),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: colors.primary, width: 1.5),
      ),
      suffixIcon: suffixIcon,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return AlertDialog(
      backgroundColor: colors.surfaceContainerHigh,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      constraints: const BoxConstraints(maxWidth: 560),
      insetPadding: const EdgeInsets.all(24),
      scrollable: true,
      icon: Icon(Icons.dns_rounded, color: colors.secondary, size: 32),
      title: const Text('弹幕服务器与凭证'),
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '可对接兼容弹弹play v2 接口的自定义服务（如 danmu_api），或填写弹弹play 开放平台 AppId / AppSecret。',
              style: textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _urlController,
              keyboardType: TextInputType.url,
              onChanged: (_) => _clearFeedback(),
              decoration: _fieldDecoration(
                context,
                label: '弹幕 API 地址',
                hint: ApiEndpoints.dandanAPIDomain,
                helper: '留空使用弹弹play 官方；支持带路径前缀（如 https://host/token）',
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _appIdController,
              onChanged: (_) => _clearFeedback(),
              decoration: _fieldDecoration(
                context,
                label: 'AppId（可选）',
                helper: '使用官方接口时必填；免鉴权自建服务可留空',
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _appSecretController,
              obscureText: _obscureSecret,
              onChanged: (_) => _clearFeedback(),
              decoration: _fieldDecoration(
                context,
                label: 'AppSecret（可选）',
                helper: '与 AppId 配套使用',
                suffixIcon: IconButton(
                  tooltip: _obscureSecret ? '显示' : '隐藏',
                  icon: Icon(
                    _obscureSecret
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                  onPressed: () =>
                      setState(() => _obscureSecret = !_obscureSecret),
                ),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: textTheme.bodySmall?.copyWith(color: colors.error),
              ),
            ],
            if (_testStatus != null) ...[
              const SizedBox(height: 12),
              Text(
                _testStatus!,
                style: textTheme.bodySmall?.copyWith(
                  color: _testSucceeded ? colors.primary : colors.error,
                ),
              ),
            ],
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: _testing || _saving ? null : _testConnection,
                icon: _testing
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.network_check_rounded, size: 18),
                label: Text(_testing ? '测试中…' : '测试连接'),
              ),
            ),
          ],
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
      actionsOverflowButtonSpacing: 8,
      actions: [
        TextButton(
          onPressed: _saving || _testing ? null : _resetToDefault,
          child: const Text('恢复默认'),
        ),
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _saving || _testing ? null : _save,
          child: const Text('保存'),
        ),
      ],
    );
  }
}
