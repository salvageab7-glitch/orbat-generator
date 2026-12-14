/// 配置存储 —— API Key、渲染脚本路径、上次使用的目录
///
/// 带 schema 版本号：配置文件结构变化时能识别并迁移，不丢用户已有设置。
///
/// API Key 使用 Windows DPAPI 或 Android Keystore；旧 XOR 格式仅读取迁移，不再写入。
library;

import 'dart:convert';
import 'dart:io';

import '../core/logger.dart';
import '../core/secret_store.dart';

class SettingsStore {
  /// 配置文件 schema 版本。新增字段/改语义时递增，并在 _migrate 里写迁移逻辑。
  static const int currentConfigVersion = 11;

  /// 默认 API 地址（DeepSeek；可改为任意 OpenAI 兼容 /v1 地址）。
  static const String defaultApiBaseUrl = 'https://api.deepseek.com';
  static const String defaultDeepSeekModel = 'deepseek-flash';

  /// 已知模型预设（id → 显示名）。可自由填写不在列表里的模型 id。
  static const Map<String, String> knownModels = {
    'deepseek-flash': 'DeepSeek Flash（快，推荐）',
    'deepseek-chat': 'DeepSeek Chat（稳）',
    'deepseek-reasoner': 'DeepSeek Reasoner（推理强，慢）',
  };

  String _apiKey;
  bool _apiKeyFromEnvironment = false;

  String get apiKey => _apiKey;

  set apiKey(String value) {
    _apiKey = value;
    _apiKeyFromEnvironment = false;
  }

  String model;
  String renderScriptPath;
  String lastDir;

  /// OpenAI 兼容 API 的基址（到 /v1 为止）。
  String apiBaseUrl;

  /// 服务类型：'deepseek'（默认）或 'openai'（OpenAI 兼容）。
  String providerType;

  /// PNG 是否白底（false = 透明底，方便叠自定义背景图）
  bool whiteBackground;

  /// 渲染指挥层级：'2' 或 '3'。默认 '3'（更紧凑）；2 仅供特殊宽树。
  String commandLevels;

  /// 输出目录（空 = 用默认：exe 同级「输出文件存档\」）。
  /// 用户可通过「更改目录」按钮设置，持久化到 config.json。
  String outputDir;

  /// 工作模式：0=纯软件 1=混合(软件+CLI) 2=插件(Agent全权)
  /// 默认 0（纯软件模式）
  int mode;

  /// 产物开关：出图时输出哪些文件
  bool emitJson;
  bool emitPng;
  bool emitSvg;

  /// 全中文输出（v0.4，默认开）：
  ///   true  → AI 输出的名称与注释都是中文（外文单位译名）
  ///   false → 保留原文称号/番号/注释，便于与原图逐字对照
  bool forceChinese;

  /// 界面语言：'zh' / 'en'（默认跟随系统）
  String language;

  /// 界面风格：'classic'（现有界面）/ 'onyx'（Onyx Chapters 实验风格）
  String uiStyle;

  /// 是否已跑过首次启动自检（只自动跑一次，之后可在界面手动触发）
  bool firstRunSelfCheckDone;

  /// 首次启动是否已经选过使用模式（选了就不再弹模式选择）
  bool modeChosen;

  /// 首次启动是否已经选过界面语言（选过就不再弹语言选择）
  ///
  /// 注意与 [language] 的区别：`language` 是当前值（''=跟随系统），
  /// 这里是"问过没有"。新装用户 language 为空且 languageChosen=false，
  /// 启动时才会弹一次语言选择框。
  bool languageChosen;

  /// 已经看过「使用引导」的版本号（如 `0.4.0-beta`）。与当前版本不一致 → 启动时弹一次。
  String onboardedVersion;

  /// 配置文件的 schema 版本（0 表示老版本、还没打版本号）
  int configVersion;

  SettingsStore({
    String apiKey = '',
    this.apiBaseUrl = defaultApiBaseUrl,
    this.providerType = 'deepseek',
    this.model = 'deepseek-flash',
    this.renderScriptPath = '',
    this.lastDir = '',
    this.whiteBackground = true,
    this.commandLevels = '3',
    this.outputDir = '',
    this.mode = 0,
    this.emitJson = true,
    this.emitPng = true,
    this.emitSvg = false,
    this.forceChinese = true,
    this.language = '',
    this.uiStyle = 'onyx',
    this.firstRunSelfCheckDone = false,
    this.modeChosen = false,
    this.languageChosen = false,
    this.onboardedVersion = '',
    this.configVersion = currentConfigVersion,
  }) : _apiKey = apiKey;

  /// 安卓端配置目录（应用私有 support 目录下 config/）。
  /// main() 启动时由 path_provider 初始化；null = 尚未初始化（退化到回退目录）。
  static Directory? androidConfigDir;

  /// 实际用于读写的配置文件。正常情况下就是 [configDir]/config.json；
  /// 配置目录不可写（低完整性/沙箱/受控环境）时退到 exe 旁的可写目录。
  static File? _activeFile;
  static bool _usingFallback = false;
  static String? _fallbackReason;

  static bool get usingFallback => _usingFallback;
  static String? get fallbackReason => _fallbackReason;

  /// 当前实际配置路径（用于日志/设置页显示）。
  static String get configPath => (_activeFile ?? _file).path;

  /// 配置文件目录：%APPDATA%\OrbatGenerator（Windows）
  /// / 应用私有目录 config/（Android，path_provider）
  /// / ~/.config/orbat（其他，回退）
  static Directory get configDir {
    if (Platform.isWindows) {
      final appData = Platform.environment['APPDATA'];
      if (appData != null && appData.isNotEmpty) {
        return Directory('$appData/OrbatGenerator');
      }
    }
    if (Platform.isAndroid) {
      final d = androidConfigDir;
      if (d != null) return d;
      // path_provider 尚未初始化时退到应用 cache（logger 也用它），至少可写
      return Directory('${Directory.systemTemp.path}/orbat-config');
    }
    final home = Platform.environment['HOME'] ?? '.';
    return Directory('$home/.config/orbat');
  }

  static File get _file => File('${configDir.path}/config.json');

  /// 配置目录写不进去时的候选位置（按“最便携、最可能可写”排序）。
  static List<Directory> _fallbackDirs() {
    final dirs = <Directory>[];
    void add(Directory? d) {
      if (d == null) return;
      final p = d.path.toLowerCase();
      if (dirs.any((x) => x.path.toLowerCase() == p)) return;
      dirs.add(d);
    }

    try {
      final exeDir = File(Platform.resolvedExecutable).parent;
      add(Directory('${exeDir.path}${Platform.pathSeparator}orbat-config'));
    } catch (_) {}
    try {
      add(Directory(
          '${Directory.current.path}${Platform.pathSeparator}orbat-config'));
    } catch (_) {}
    final local = Platform.environment['LOCALAPPDATA'];
    if (local != null && local.isNotEmpty) {
      add(Directory('$local${Platform.pathSeparator}OrbatGenerator'));
    }
    try {
      add(Directory(
          '${Directory.systemTemp.path}${Platform.pathSeparator}orbat-config'));
    } catch (_) {}
    return dirs;
  }

  static bool _probeWritable(Directory dir) {
    try {
      if (!dir.existsSync()) dir.createSync(recursive: true);
      final probe =
          File('${dir.path}${Platform.pathSeparator}.config_probe_$pid');
      probe.writeAsStringSync('ok');
      probe.deleteSync();
      return true;
    } catch (_) {
      return false;
    }
  }

  static Directory? _firstWritableFallback() {
    for (final d in _fallbackDirs()) {
      if (d.path.toLowerCase() == configDir.path.toLowerCase()) continue;
      if (_probeWritable(d)) return d;
    }
    return null;
  }

  static Future<SettingsStore> load() async {
    _activeFile = null;
    _usingFallback = false;
    _fallbackReason = null;
    final store = SettingsStore(renderScriptPath: await _guessRenderScript());
    // 环境变量优先：分发给其他用户 / AI Agent 调用时，本机往往没有
    // config.json，用 DEEPSEEK_API_KEY 环境变量传 key 最方便，也避免在
    // 共享机器上把 key 写进配置文件。放在 if 外，无配置文件时同样生效。
    final envKey = (Platform.environment['DEEPSEEK_API_KEY'] ??
            Platform.environment['OPENAI_API_KEY'] ??
            '')
        .trim();
    final envBase = (Platform.environment['OPENAI_BASE_URL'] ?? '').trim();
    if (envKey.trim().isNotEmpty) {
      store.apiKey = envKey.trim();
      store._apiKeyFromEnvironment = true;
    }
    var needsConfigRewrite = false;
    final primary = _file;
    final primaryWritable = _probeWritable(configDir);
    File? source;
    if (primaryWritable) {
      source = primary;
      // 正常情况下以 %APPDATA% 为准；但若上次在受限环境里写到了便携位置，
      // 且那份更新，则读便携配置，避免“设置看起来丢了”。
      File? newestFallback;
      for (final d in _fallbackDirs()) {
        final f = File('${d.path}${Platform.pathSeparator}config.json');
        try {
          if (f.existsSync() &&
              (newestFallback == null ||
                  f
                      .lastModifiedSync()
                      .isAfter(newestFallback.lastModifiedSync()))) {
            newestFallback = f;
          }
        } catch (_) {}
      }
      try {
        if (newestFallback != null &&
            (!primary.existsSync() ||
                newestFallback
                    .lastModifiedSync()
                    .isAfter(primary.lastModifiedSync()))) {
          source = newestFallback;
        }
      } catch (_) {}
    } else {
      final fallback = _firstWritableFallback();
      _usingFallback = true;
      _fallbackReason = '配置目录不可写：${configDir.path}';
      _activeFile = fallback == null
          ? primary
          : File('${fallback.path}${Platform.pathSeparator}config.json');
      File? fbSource;
      try {
        if (await _activeFile!.exists()) fbSource = _activeFile;
      } catch (_) {}
      if (fbSource == null && await primary.exists()) fbSource = primary;
      source = fbSource;
      AppLogger.instance.warn(
          'config', '配置目录不可写，设置将保存到：${_activeFile?.path ?? primary.path}');
    }
    _activeFile ??= primary;
    try {
      if (source != null && await source.exists()) {
        final map =
            jsonDecode(await source.readAsString()) as Map<String, dynamic>;
        // 仅当环境变量没提供 key 时才用配置文件里的
        if (store.apiKey.isEmpty) {
          final raw = (map['apiKey'] ?? '').toString();
          store.apiKey = await SecretStore.open(raw);
          if (raw.isNotEmpty && SecretStore.isLegacy(raw)) {
            // 老格式（固定 XOR）只为迁移而读取；加载后立即尝试安全重写。
            needsConfigRewrite = store.apiKey.isNotEmpty;
            AppLogger.instance.info('secret', '检测到旧格式密钥，将迁移到平台安全存储');
          }
        }
        store.model = (map['model'] ?? 'deepseek-flash').toString();
        final base = (map['apiBaseUrl'] ?? defaultApiBaseUrl).toString().trim();
        store.apiBaseUrl = base.isEmpty ? defaultApiBaseUrl : base;
        final rawProvider = (map['providerType'] ?? '').toString().trim();
        if (rawProvider == 'deepseek' || rawProvider == 'openai') {
          store.providerType = rawProvider;
        } else {
          // 旧配置没有 providerType：按地址推断，避免 OpenAI 地址仍显示 DeepSeek 预设。
          store.providerType =
              store.apiBaseUrl.contains('deepseek.com') ? 'deepseek' : 'openai';
        }
        final p = (map['renderScriptPath'] ?? '').toString();
        // 只在配置里的路径真实存在时才采用。否则保留 _guessRenderScript()
        // 探测到的 exe 同级 runtime/ —— 这样软件换机器/换目录分发后，
        // 旧的绝对路径失效时会自动回退到自带脚本，不会卡在无效路径上。
        if (p.isNotEmpty && File(p).existsSync()) store.renderScriptPath = p;
        store.lastDir = (map['lastDir'] ?? '').toString();
        store.whiteBackground = map['whiteBackground'] as bool? ?? true;
        store.commandLevels =
            (map['commandLevels'] ?? '3').toString() == '2' ? '2' : '3';
        store.outputDir = (map['outputDir'] ?? '').toString();
        store.mode = (map['mode'] as num?)?.toInt() ?? 0;
        store.emitJson = map['emitJson'] as bool? ?? true;
        store.emitPng = map['emitPng'] as bool? ?? true;
        store.emitSvg = map['emitSvg'] as bool? ?? false;
        // v4 新增字段：老配置没有这项时按"全中文"处理（保持老用户原有观感）
        store.forceChinese = map['forceChinese'] as bool? ?? true;
        store.language = (map['language'] ?? '').toString();
        store.uiStyle = (map['uiStyle'] ?? 'onyx').toString() == 'classic'
            ? 'classic'
            : 'onyx';
        store.firstRunSelfCheckDone =
            map['firstRunSelfCheckDone'] as bool? ?? false;
        store.modeChosen = map['modeChosen'] as bool? ?? false;
        // 老配置里若已明确选过语言（非空），视为"已问过"，升级后不再弹窗
        store.languageChosen =
            map['languageChosen'] as bool? ?? store.language.isNotEmpty;
        store.onboardedVersion = (map['onboardedVersion'] ?? '').toString();
        store.configVersion = (map['configVersion'] as num?)?.toInt() ?? 0;

        // schema 迁移：版本落后时在此补齐新字段默认值。
        // 当前从 v0/v1 → v2：whiteBackground 上面已用 ?? true 兜底，
        // 这里只更新版本号；以后有破坏性变更时在这里加分支。
        if (store.configVersion < currentConfigVersion) {
          store.configVersion = currentConfigVersion;
          needsConfigRewrite = true;
        }
        if (needsConfigRewrite) await store.save();
      }
    } catch (e) {
      // 配置损坏就用默认值，不阻塞启动——但必须留痕，否则用户"设置总是不生效"查不出来
      AppLogger.instance.warn('config', '读取 config.json 失败，使用默认值: $e');
    }
    if (envBase.isNotEmpty) store.apiBaseUrl = envBase;
    return store;
  }

  Future<void> save() async {
    try {
      String storedApiKey;
      if (_apiKeyFromEnvironment) {
        // 环境变量优先但不落盘；保存其他设置时保留现存密文。
        storedApiKey = '';
        final currentFile = _activeFile ?? _file;
        if (await currentFile.exists()) {
          try {
            final current = jsonDecode(await currentFile.readAsString());
            if (current is Map<String, dynamic>) {
              storedApiKey = (current['apiKey'] ?? '').toString();
            }
          } catch (_) {}
        }
      } else {
        storedApiKey = await SecretStore.seal(apiKey);
        if (apiKey.isNotEmpty && storedApiKey.isEmpty) {
          AppLogger.instance.warn(
            'secret',
            'API Key 未能安全加密；本次配置未写入，避免密钥丢失或降级存储',
          );
          return;
        }
      }
      final payload = jsonEncode({
        'apiKey': storedApiKey,
        'apiBaseUrl': apiBaseUrl,
        'providerType': providerType,
        'model': model,
        'renderScriptPath': renderScriptPath,
        'lastDir': lastDir,
        'whiteBackground': whiteBackground,
        'commandLevels': commandLevels,
        'outputDir': outputDir,
        'mode': mode,
        'emitJson': emitJson,
        'emitPng': emitPng,
        'emitSvg': emitSvg,
        'forceChinese': forceChinese,
        'language': language,
        'uiStyle': uiStyle,
        'firstRunSelfCheckDone': firstRunSelfCheckDone,
        'modeChosen': modeChosen,
        'languageChosen': languageChosen,
        'onboardedVersion': onboardedVersion,
        'configVersion': configVersion,
      });
      final target = _activeFile ?? _file;
      try {
        await target.parent.create(recursive: true);
        await target.writeAsString(payload);
        return;
      } catch (e) {
        // 低完整性/沙箱/受控环境下 %APPDATA% 不可写；改存到 exe 旁的可写
        // 位置，至少让设置和“首次自检已完成”能持久化。
        final fallback = _firstWritableFallback();
        if (fallback != null &&
            fallback.path.toLowerCase() != target.parent.path.toLowerCase()) {
          final f =
              File('${fallback.path}${Platform.pathSeparator}config.json');
          try {
            await f.parent.create(recursive: true);
            await f.writeAsString(payload);
            _activeFile = f;
            _usingFallback = true;
            _fallbackReason = '配置目录不可写：${target.parent.path}';
            AppLogger.instance
                .warn('config', '写入 ${target.path} 失败，已改存到 ${f.path}: $e');
            return;
          } catch (e2) {
            AppLogger.instance
                .warn('config', '写入 config.json 失败（设置将不会保存）: $e；备用位置也失败: $e2');
            return;
          }
        }
        AppLogger.instance.warn('config', '写入 config.json 失败（设置将不会保存）: $e');
        return;
      }
    } catch (e) {
      // 写失败不阻塞使用，但一定要记录：受控环境下 AppData 可能不可写，
      // 表现为"改了设置、重启又变回去"，没有这行日志根本查不出来。
      AppLogger.instance.warn('config', '写入 config.json 失败（设置将不会保存）: $e');
    }
  }

  /// 猜测渲染脚本位置（render_orbat.js）。找不到就让用户在设置里指定。
  ///
  /// 优先级：应用自带 runtime（随软件分发，最稳）→ 开发目录 → 原工作区。
  static Future<String> _guessRenderScript() async {
    final candidates = <String>[];

    // 1) 可执行文件同级的 runtime/（发布版布局）
    try {
      final exeDir = File(Platform.resolvedExecutable).parent.path;
      candidates.add('$exeDir/runtime/render_orbat.js');
    } catch (_) {}

    // 2) 开发时：项目 app/runtime/
    try {
      candidates.add('${Directory.current.path}/runtime/render_orbat.js');
      candidates.add('${Directory.current.path}/app/runtime/render_orbat.js');
    } catch (_) {}

    // （旧版本这里还有"开发机工作区"的候选路径——公开测试版不含本机特征，已删除）

    for (final c in candidates) {
      if (File(c).existsSync()) return c;
    }
    return candidates.isNotEmpty ? candidates.first : '';
  }
}
