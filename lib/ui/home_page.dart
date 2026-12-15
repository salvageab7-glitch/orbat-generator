import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'dart:ui' show FontFeature;

import 'package:flutter/rendering.dart';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../i18n/l10n.dart';
import 'l10n_ui.dart';
import 'tutorial_dialog.dart';
import '../core/app_paths.dart';
import '../core/auto_fix.dart';
import '../core/patch_repair.dart';
import '../core/schema_rules.dart';
import '../core/orbat.dart';
import '../core/sidc.dart';
import '../core/sidc_tables.dart';
import '../core/sidc_symbol_assets.dart';
import '../core/version.dart';
import '../core/logger.dart';
import '../core/batch_queue.dart';
import '../core/tree_diff.dart';
import '../core/tree_edit.dart';
import '../core/edit_history.dart';
import '../core/usage_store.dart';
import '../core/self_check.dart';
import '../pipeline.dart';
import '../ai/deepseek_client.dart';
import '../ai/model_catalog.dart';
import '../render/renderer.dart';
import '../render/webview_renderer.dart';
import '../services/plugin_bridge.dart';
import '../services/settings_store.dart';
import 'tree_view.dart';
import 'structure_graph.dart';
import 'theme/onyx_tokens.dart';
import 'theme/onyx_preview_page.dart';
import 'model_status.dart';
import 'self_check_progress_card.dart';

/// 输入模式：资料为主 / 纯文本
enum InputMode { material, textOnly }

class HomePage extends StatefulWidget {
  final SettingsStore settings;
  final String? initialJsonPath;
  final bool autoRender;
  final String? initialImagePath;
  final bool autoGenerate;
  final bool autoPoster;
  final String? posterOutPath;
  final double posterScale;
  final String? posterHq;
  final bool exitAfterPoster;
  final VoidCallback onToggleTheme;
  final VoidCallback onUiStyleChanged;

  const HomePage({
    super.key,
    required this.settings,
    required this.onToggleTheme,
    required this.onUiStyleChanged,
    this.initialJsonPath,
    this.autoRender = false,
    this.initialImagePath,
    this.autoGenerate = false,
    this.autoPoster = false,
    this.posterOutPath,
    this.posterScale = 2.0,
    this.posterHq,
    this.exitAfterPoster = false,
  });

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  File? _image;
  final _textCtrl = TextEditingController();
  InputMode _inputMode = InputMode.material;
  final _jsonCtrl = TextEditingController();

  OrbatNode? _tree;
  ValidationReport? _report;
  String _jsonText = '';

  /// 校验问题点击后要聚焦的树节点路径
  String? _focusPath;

  /// 批量任务队列
  BatchQueue? _batchQueue;
  bool _batchBusy = false;

  /// 用于结果对比的"上一版"树
  OrbatNode? _previousTree;
  TreeDiff? _lastDiff;
  String? _pngPath;
  String? _svgPath;

  bool _busy = false;
  bool _selfCheckRunning = false;

  /// 窄屏（手机）当前分页：0=资料 1=编制树 2=预览
  /// 窄屏（手机）当前分页：0=资料 1=编制 2=预览 3=Onyx 概览
  int _mobilePane = 0;

  /// 桌面端三步面板：0 资料输入 / 1 编辑 / 2 出图。
  int _step = 0;
  String _structureView = 'graph';

  /// 结构图里手动指定的一级 HQ 单位（null = 无 HQ）。
  String? _structureHq;

  /// 新增下级后让结构图展开该节点。
  String? _revealPath;
  final EditHistory _history = EditHistory();
  bool _dirty = false;
  int _treeRevision = 0;

  /// 对话框宽度：桌面用固定宽，手机（屏宽不足时）收窄到屏宽-48，
  /// 否则 AlertDialog 内容会报 RIGHT OVERFLOWED BY xx PIXELS
  double _dialogW(double desktop) {
    final sw = MediaQuery.of(context).size.width;
    return sw - 48 < desktop ? sw - 48 : desktop;
  }

  String _stage = tr('就绪');
  final List<String> _log = [];

  // ---- 出图进度 ----
  bool _rendering = false;
  String _renderStageName = '准备';
  double _renderProgress = 0;
  Duration _renderElapsed = Duration.zero;
  final List<String> _renderLog = [];
  Timer? _renderTicker;
  String? _lastRenderLogPath;

  /// Android 出图用的隐藏 WebView：挂在主界面底层，前台只显示进度。
  WebViewController? _androidRenderController;

  @override
  void dispose() {
    _renderTicker?.cancel();
    _textCtrl.dispose();
    _jsonCtrl.dispose();
    super.dispose();
  }

  /// 校验手工编辑后的 JSON，并把结果反映到树上
  void _validateEditedJson() {
    final parsed = parseTreeJson(_jsonText);
    if (parsed == null) {
      _snack(tr('JSON 解析失败，请检查语法（括号、逗号、引号）'));
      _appendLog('JSON 解析失败');
      return;
    }
    final report = OrbatValidator.validate(parsed);
    setState(() {
      _tree = parsed;
      _report = report;
    });
    _appendLog(
      '手工 JSON 校验：${parsed.count} 节点，红牌 ${report.redCount}，软警告 ${report.warnCount}',
    );
    _snack(
      report.ok
          ? '校验通过：${parsed.count} 节点，${report.warnCount} 条提示'
          : '发现 ${report.redCount} 个红牌错误，详见结构视图',
    );
  }

  // ---------------------------------------------------------------- 动作

  void _appendLog(String msg) {
    final t = DateTime.now().toIso8601String().substring(11, 19);
    setState(() {
      _log.insert(0, '[$t] $msg');
      if (_log.length > 200) _log.removeLast();
    });
  }

  Future<void> _pickImage() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const [
        'png',
        'jpg',
        'jpeg',
        'webp',
        'bmp',
        'pdf',
        'doc',
        'docx',
      ],
      allowMultiple: false,
      dialogTitle: '选择编制资料（图片 / PDF / DOC）',
    );
    if (result == null || result.files.isEmpty) return;
    final path = result.files.single.path;
    if (path == null) return;

    final ext = path.toLowerCase().split('.').last;
    final isDoc = const ['pdf', 'doc', 'docx'].contains(ext);

    if (isDoc) {
      // PDF/DOC 走视觉模型需要逐页转图，token 消耗会是图片的几倍到十几倍。
      // 先明确告知，由用户决定是否继续。
      final go = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr('PDF / DOC 会显著增加消耗')),
          content: Text(
            tr(
              '把一个 PDF 交给视觉模型，需要逐页转成图片，'
              'token 消耗通常是单张图片的 3-10 倍，页数多的文件尤其明显。\n\n'
              '更省的做法：\n'
              '· 只截取需要的那一页导出为 PNG 再导入\n'
              '· 或把文字复制到「纯文本」模式\n\n'
              '当前版本尚未开放 PDF/DOC 的直接解析，'
              '继续会提示你改用截图或文本。',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('取消')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr('我知道了')),
            ),
          ],
        ),
      );
      if (go != true) return;
      _snack(tr('请截图后导入图片，或把文字粘贴到「纯文本」模式'));
      _appendLog('选择了 $ext 文件：解析功能未开放，已提示改用截图/文本');
      return;
    }

    setState(() {
      _image = File(path);
      widget.settings.lastDir = File(path).parent.path;
    });
    await widget.settings.save();
    _appendLog('已选择图片：${result.files.single.name}');
  }

  @override
  void initState() {
    super.initState();
    if (widget.settings.uiStyle == 'onyx') _mobilePane = 3;
    // 内置示例：桌面释放到 exe 同级「编制JSON」，安卓释放到 Download/orbat_samples。
    unawaited(_ensureBundledSample());
    // 安卓端：出图走 WebView 线上渲染（方案 A）。注册到 pipeline 静态 hook，
    // 之后所有 pipeline.render() 调用（含自检冒烟）都会自动分流到这里。
    if (Platform.isAndroid) {
      final WebViewController controller =
          WebViewController.fromPlatformCreationParams(
        AndroidWebViewControllerCreationParams(),
      )
            ..setJavaScriptMode(JavaScriptMode.unrestricted)
            ..setBackgroundColor(Colors.transparent);
      (controller.platform as AndroidWebViewController)
        ..setMediaPlaybackRequiresUserGesture(false)
        ..setOnShowFileSelector((_) async => const []);
      _androidRenderController = controller;

      // 启动时先落一个明确的 idle（runId=null），避免旧 lastRun 被误判成本次。
      Future<void>.microtask(() async {
        try {
          await PluginBridge.writeStatus({
            'state': 'idle',
            'runId': null,
            'triggerAt': null,
            'total': 0,
            'done': 0,
            'files': <Map<String, dynamic>>[],
          });
          await PluginBridge.ensurePromptsCurrent();
        } catch (_) {}
      });

      OrbatPipeline.androidRenderHook = (normalizedJson, outputBase) async {
        if (!mounted || _androidRenderController == null) {
          return RenderResult(
            ok: false,
            error: '界面已关闭，无法出图',
            elapsed: Duration.zero,
          );
        }
        // WebView 挂在主界面底层，前台只由 _buildRenderProgress 显示进度。
        return WebViewRenderer.render(
          _androidRenderController!,
          WebViewRenderJob(
            normalizedJson: normalizedJson,
            outputBase: outputBase,
            whiteBackground: widget.settings.whiteBackground,
          ),
          onLog: _onRenderLog,
        );
      };
      // 插件 intent 和启动自动扫描仅在用户明确选择模式三后生效。
      //   am start -a com.orbat.orbat_core.plugin.RUN
      const pluginChannel = MethodChannel('orbat/storage');
      pluginChannel.setMethodCallHandler((call) async {
        if (call.method == 'pluginRun') {
          if (widget.settings.mode != 2) {
            AppLogger.instance.info('plugin', '忽略外部触发：用户未选择 Agent 插件模式');
            return;
          }
          // 先切回主界面（渲染页可能还压在栈顶）
          if (mounted && Navigator.of(context).canPop()) {
            Navigator.of(context).popUntil((r) => r.isFirst);
          }
          await _runPluginBridge();
        }
      });
      // 冷启动时 intent 先于 Dart 到达：向原生拉取挂起的触发
      Timer(const Duration(milliseconds: 1200), () async {
        try {
          final pending = await pluginChannel.invokeMethod<bool>(
            'consumePendingRun',
          );
          if (pending == true) {
            if (widget.settings.mode == 2) {
              await _runPluginBridge();
            } else {
              AppLogger.instance.info('plugin', '忽略冷启动触发：用户未选择 Agent 插件模式');
            }
            return;
          }
        } catch (_) {}
        // 确定性的「打开即处理」：不依赖 intent 残留——只要权限已授且
        // 交接目录有待处理 JSON，打开 App 就自动跑批（手机端 Agent 主路径）
        Timer(const Duration(milliseconds: 800), () async {
          if (!mounted) return;
          if (_busy) {
            AppLogger.instance.info('plugin', '自动扫描跳过：当前正在处理其他任务');
            return;
          }
          if (widget.settings.mode != 2) {
            AppLogger.instance.info('plugin', '自动扫描跳过：未选择模式三');
            return;
          }
          try {
            final granted = await pluginChannel.invokeMethod<bool>(
              'isManageStorageGranted',
            );
            if (granted != true) {
              AppLogger.instance.info('plugin', '自动扫描跳过：存储权限未授予');
              return;
            }
            PluginBridge.ensureDirs();
            final pendingFiles = await PluginBridge.scanInbox();
            if (pendingFiles.isEmpty) {
              AppLogger.instance.info('plugin', '自动扫描：inbox 无待处理 JSON');
              return;
            }
            await _runPluginBridge();
          } catch (e) {
            AppLogger.instance.warn('plugin', '自动扫描失败: $e');
          }
        });
      });
    }
    // 命令行直接识图：`启动.exe 图.png --generate`
    final img = widget.initialImagePath;
    if (img != null && img.isNotEmpty && widget.autoGenerate) {
      Timer(const Duration(milliseconds: 300), () async {
        if (!mounted) return;
        setState(() {
          _image = File(img);
          _inputMode = InputMode.material;
          widget.settings.lastDir = File(img).parent.path;
        });
        await widget.settings.save();
        _appendLog('命令行载入图片：${File(img).uri.pathSegments.last}');
        await _generate();
        // 若同时给了 --render，识图后接着出图
        if (widget.autoRender && mounted && _tree != null) {
          // 等一帧确保识图阶段的 setState 生效
          await Future<void>.delayed(const Duration(milliseconds: 300));
          await _render();
        }
      });
    }
    final p = widget.initialJsonPath;
    if (p != null && p.isNotEmpty) {
      // 不用 addPostFrameCallback：实测命令行带 JSON 启动时，窗口在后台/不可见
      // 场景下第一帧可能迟迟不绘制，回调永不触发，导致"启动但不自动出图"。
      // 用 Timer 延迟执行，不依赖渲染帧。
      Timer(const Duration(milliseconds: 300), () async {
        await _loadJsonFile(p);
        if (widget.autoRender) {
          await Future<void>.delayed(const Duration(milliseconds: 400));
          if (mounted) await _render();
        }
        if (widget.autoPoster) {
          await Future<void>.delayed(const Duration(milliseconds: 400));
          if (mounted) await _renderPoster();
        }
      });
    }
    // 未配置 API Key 时的首次引导：双击启动才弹（命令行自动任务不打扰）。
    final hasCliTask = (widget.initialImagePath ?? '').isNotEmpty ||
        (widget.initialJsonPath ?? '').isNotEmpty;
    if (!hasCliTask &&
        (!widget.settings.languageChosen ||
            !widget.settings.modeChosen ||
            widget.settings.onboardedVersion != kAppVersion)) {
      // 首次启动 / 升级到新版本：语言 → 模式 → 3 页使用引导（每版本一次）。
      Timer(const Duration(milliseconds: 400), _firstRunFlow);
    } else {
      if (!hasCliTask &&
          widget.settings.mode != 2 &&
          widget.settings.apiKey.trim().isEmpty) {
        Timer(const Duration(milliseconds: 600), _showApiKeyGuide);
      }
      // 首次启动自动跑一次自检（含出图冒烟）：新用户第一件事就知道环境行不行
      if (!hasCliTask && !widget.settings.firstRunSelfCheckDone) {
        Timer(
          const Duration(milliseconds: 1800),
          () => _runSelfCheck(markFirstRun: true),
        );
      }
    }
    // 配置目录不可写时（低完整性/沙箱/受控环境）明确告知实际保存位置，
    // 否则用户只会看到“设置改了重启又变回去”。
    if (SettingsStore.usingFallback) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _snack(tf('配置目录不可写，设置将保存到：{path}', {'path': SettingsStore.configPath}));
      });
    }
  }

  /// 首启无 Key 引导：告诉用户去哪申请、在哪填，一键直达设置。
  /// 首次启动引导链：语言 → 模式 →（需要才）Key → 自检
  ///
  /// 拆成一条链而不是各自起 Timer：两个对话框同时弹出会互相盖住，
  /// 而且模式对话框的文案要先按已确定的语言渲染。
  Future<void> _firstRunFlow() async {
    if (!mounted) return;
    if (!widget.settings.languageChosen) {
      await _showLanguageChooser();
      if (!mounted) return;
    }
    // 每版本一次：3 页使用引导（第 1 页先问模式）。
    if (widget.settings.onboardedVersion != kAppVersion) {
      await _showOnboarding();
      return;
    }
    if (!widget.settings.modeChosen) {
      // 模式对话框内部会按分支接上 Key 引导 / 模式三说明 / 自检
      await _showModeChooser();
      return;
    }
    if (widget.settings.mode != 2 && widget.settings.apiKey.trim().isEmpty) {
      await _showApiKeyGuide();
    }
    if (!widget.settings.firstRunSelfCheckDone && mounted) {
      await _runSelfCheck(markFirstRun: true);
    }
  }

  /// 首次启动：选择界面语言
  ///
  /// 默认值来自系统语言（中文系统 → 中文，其他语言 → 英文），用户点一下就能改。
  /// 直接回车/点「继续」即接受默认值——不阻塞只想快点用起来的人。
  Future<void> _showLanguageChooser() async {
    if (!mounted) return;
    var picked = L10n.current;

    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx2, setD) => AlertDialog(
          title: Text(tr('选择界面语言')),
          content: SizedBox(
            width: _dialogW(460),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  tf('检测到系统语言 {loc}，已默认选中对应语言；之后可随时在设置里更改。', {
                    'loc': L10n.systemLanguageLabel,
                  }),
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(ctx2).hintColor,
                  ),
                ),
                const SizedBox(height: 12),
                _pickOption(
                  ctx2,
                  () => setD(() => picked = AppLang.zh),
                  picked == AppLang.zh,
                  '中文',
                  tr('简体中文界面'),
                ),
                _pickOption(
                  ctx2,
                  () => setD(() => picked = AppLang.en),
                  picked == AppLang.en,
                  'English',
                  'English interface',
                ),
              ],
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(ctx2).pop(true),
              child: Text(tr('继续')),
            ),
          ],
        ),
      ),
    );

    widget.settings.language = picked == AppLang.en ? 'en' : 'zh';
    widget.settings.languageChosen = true;
    applyLanguage(widget.settings.language);
    await widget.settings.save();
    AppLogger.instance.info('ui', '首次启动选择界面语言: ${widget.settings.language}');
  }

  /// 首次启动：选择使用模式
  ///
  /// 这一步放在最前面是有原因的：模式三（Agent 插件）**不需要 API Key**。
  /// 以前不管当前是什么模式，一律先弹「填 Key」，只用 Agent 的用户会以为必须买 Key。
  Future<void> _showModeChooser() async {
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx2, setD) => AlertDialog(
          title: Text(tr('选择使用模式')),
          content: SizedBox(
            width: _dialogW(560),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  tr(
                    '桌面端三种模式可随时切换；安卓端模式二（软件+CLI）不支持。'
                    '模式一需要 API Key，模式三不需要。',
                  ),
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(ctx2).hintColor,
                  ),
                ),
                const SizedBox(height: 12),
                _modeOption(
                  ctx2,
                  setD,
                  0,
                  tr('识图生成（模式一）'),
                  tr('在本软件界面里识图、校验、出图。需要 API Key。'),
                ),
                // 安卓端暂不支持模式二（无 CLI）
                if (!Platform.isAndroid)
                  _modeOption(
                    ctx2,
                    setD,
                    1,
                    tr('命令行（模式二）'),
                    tr('软件里配 Key，命令行 orbat-cli 供脚本 / Agent 调用。需要 API Key。'),
                  )
                else
                  _modeOption(
                    ctx2,
                    setD,
                    1,
                    tr('命令行（模式二，安卓暂不支持）'),
                    tr('CLI 依赖桌面环境，安卓端二期再评估。请选模式一或模式三。'),
                  ),
                _modeOption(
                  ctx2,
                  setD,
                  2,
                  tr('Agent 交接（模式三）'),
                  tr('用 orbat-cli prompts 导出提示词交给外部 Agent 识图；本软件不配 Key。'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx2).pop(false),
              child: Text(tr('稍后再说')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx2).pop(true),
              child: Text(tr('确定')),
            ),
          ],
        ),
      ),
    );

    widget.settings.modeChosen = true;
    setState(() {});
    await widget.settings.save();
    AppLogger.instance.info(
      'ui',
      '首次启动选择模式: ${widget.settings.mode}（confirmed=$ok）',
    );

    if (widget.settings.mode == 2) {
      if (mounted) await _explainAgentMode();
    } else if (widget.settings.apiKey.trim().isEmpty) {
      if (mounted) await _showApiKeyGuide();
    }
    if (!widget.settings.firstRunSelfCheckDone && mounted) {
      await _runSelfCheck(markFirstRun: true);
    }
  }

  /// 使用引导（3 页）：① 选模式 ② 本地出图与示例 ③ 自检与切换。
  ///
  /// 每版本弹一次（`settings.onboardedVersion`）；设置里可重新发起（replay=true 不再续接 Key/自检）。
  Future<void> _showOnboarding({bool replay = false}) async {
    if (!mounted) return;
    int page = 0;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx2, setD) {
          final theme = Theme.of(ctx2);
          final String sampleDir =
              Platform.isAndroid ? kAndroidSampleDir : desktopSampleDir;
          Widget bullet(String text) => Padding(
                padding: const EdgeInsets.only(bottom: 9),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 7, right: 9),
                      child: Icon(Icons.circle,
                          size: 6, color: theme.colorScheme.primary),
                    ),
                    Expanded(
                      child: Text(text, style: const TextStyle(fontSize: 13)),
                    ),
                  ],
                ),
              );
          const List<String> titles = [
            '欢迎使用（1/3）· 选择模式',
            '欢迎使用（2/3）· 本地出图与示例',
            '欢迎使用（3/3）· 自检与切换',
          ];
          return AlertDialog(
            title: Text(tr(titles[page])),
            content: SizedBox(
              width: _dialogW(640),
              child: SingleChildScrollView(
                child: page == 0
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            tr('先确认你准备怎么用（之后可随时在设置里切换）：'),
                            style: TextStyle(
                                fontSize: 12, color: theme.hintColor),
                          ),
                          const SizedBox(height: 10),
                          _modeOption(ctx2, setD, 0, tr('识图生成（模式一）'),
                              tr('在本软件界面里识图、校验、出图。需要 API Key。')),
                          if (!Platform.isAndroid)
                            _modeOption(ctx2, setD, 1, tr('命令行（模式二）'),
                                tr('软件里配 Key，命令行 orbat-cli 供脚本 / Agent 调用。需要 API Key。'))
                          else
                            _modeOption(ctx2, setD, 1, tr('命令行（模式二，安卓暂不支持）'),
                                tr('CLI 依赖桌面环境。请选模式一或模式三。')),
                          _modeOption(ctx2, setD, 2, tr('Agent 交接（模式三）'),
                              tr('用 orbat-cli prompts 导出提示词交给外部 Agent 识图；本软件不配 Key。')),
                        ],
                      )
                    : page == 1
                        ? Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              bullet(tr('顶栏「出图」= 本地海报风 PNG：白底，含标题/梯队/图例/页脚；离线可用，不需要 Node.js、Chrome 或网络。')),
                              bullet(tr('线上兼容出图收在右上角「⋯」菜单，默认不跑；需要时再点。')),
                              bullet(tf('示例编制已放在：{p}', {'p': sampleDir})),
                              bullet(Platform.isAndroid
                                  ? tr('在「打开编制 JSON」的文件选择器里进入这个文件夹，即可选示例《1981 苏联海军步兵旅》试用。')
                                  : tr('点「打开编制 JSON」会默认打开这个文件夹，可直接选示例《1981 苏联海军步兵旅》试用。')),
                              bullet(tr('想用别的档案，把 JSON 放进该文件夹即可。')),
                            ],
                          )
                        : Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              bullet(tr('顶栏盾牌 = 环境自检：本地优先检查军标素材、海报布局，并真渲染一张小图验证出图链路。')),
                              bullet(tr('模式一/二识图需要 API Key；模式三由外部 Agent 识图，不需要 Key。')),
                              bullet(tr('右上角齿轮 → 设置：可随时切换模式/语言/commandLevels，也能「重新查看使用引导」。')),
                              bullet(tr('出图失败先看下方「运行日志」，再跑一次环境自检。')),
                            ],
                          ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx2).pop(),
                child: Text(tr('跳过')),
              ),
              if (page > 0)
                TextButton(
                  onPressed: () => setD(() => page -= 1),
                  child: Text(tr('上一步')),
                ),
              FilledButton(
                onPressed: () {
                  if (page < 2) {
                    setD(() => page += 1);
                  } else {
                    Navigator.of(ctx2).pop();
                  }
                },
                child: Text(page < 2 ? tr('下一步') : tr('开始使用')),
              ),
            ],
          );
        },
      ),
    );
    widget.settings.modeChosen = true;
    widget.settings.onboardedVersion = kAppVersion;
    setState(() {});
    await widget.settings.save();
    AppLogger.instance.info(
      'ui',
      '使用引导完成: v=$kAppVersion replay=$replay mode=${widget.settings.mode}',
    );
    if (replay || !mounted) return;
    if (widget.settings.mode != 2 && widget.settings.apiKey.trim().isEmpty) {
      await _showApiKeyGuide();
    }
    if (!widget.settings.firstRunSelfCheckDone && mounted) {
      await _runSelfCheck(markFirstRun: true);
    }
  }

  /// 模式选项卡片（选中态高亮）
  Widget _modeOption(
    BuildContext ctx,
    StateSetter setD,
    int value,
    String title,
    String subtitle,
  ) {
    // 安卓端模式二（软件+CLI）不支持：卡片展示但不能选中。
    final bool enabled = !(Platform.isAndroid && value == 1);
    return _pickOption(
      ctx,
      () => setD(() => widget.settings.mode = value),
      widget.settings.mode == value,
      title,
      subtitle,
      enabled: enabled,
    );
  }

  /// 通用单选项卡片：语言、模式共用（只有一处样式，避免两套视觉）
  Widget _pickOption(
    BuildContext ctx,
    VoidCallback onTap,
    bool selected,
    String title,
    String subtitle, {
    bool enabled = true,
  }) {
    final scheme = Theme.of(ctx).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Opacity(
        opacity: enabled ? 1 : 0.55,
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: enabled ? onTap : null,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: selected ? scheme.primary : Theme.of(ctx).dividerColor,
                width: selected ? 1.6 : 1,
              ),
              color: selected ? scheme.primary.withValues(alpha: 0.06) : null,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  selected
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                  size: 18,
                  color: selected ? scheme.primary : Theme.of(ctx).hintColor,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 11,
                          color: Theme.of(ctx).hintColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 模式三说明（不弹 Key 引导，改讲 Agent 流程）
  Future<void> _explainAgentMode() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('模式三：不需要 API Key')),
        content: SizedBox(
          width: _dialogW(520),
          child: Text(
            tr(
              '本软件不会向你要 Key。工作方式是：\n\n'
              '1. 用 orbat-cli prompts 导出识图提示词；\n'
              '2. 把提示词和图交给你的 Agent（它用自己的模型）；\n'
              '3. 把 Agent 产出的 JSON 贴回本软件，校验与出图仍然可用。\n\n'
              '之后想在界面里直接识图，随时在设置里切到模式一/二并填写 Key。',
            ),
            style: const TextStyle(fontSize: 12, height: 1.6),
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(tr('知道了')),
          ),
        ],
      ),
    );
  }

  Future<void> _showApiKeyGuide() async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('先配置 API Key')),
        content: Text(
          tr(
            '识图功能需要 OpenAI 兼容 API 的 Key：\n\n'
            '1. 在 API 提供方（DeepSeek / OpenAI 等）创建 Key；\n'
            '2. 点下方「打开设置」粘贴 Key，并按需填写 API 地址与模型 id；\n'
            '3. 出图（本地海报 PNG）不需要 Key、Node 或网络；仅「兼容出图（线上）」才需要 Node 24+ 与浏览器。\n\n'
            '之后可随时在右上角设置里修改。',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr('稍后再说')),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              _openSettings();
            },
            child: Text(tr('打开设置')),
          ),
        ],
      ),
    );
  }

  /// 读取一个编制 JSON 并展示（命令行启动、或「打开 JSON」都走这里）
  Future<void> _loadJsonFile(String path) async {
    try {
      final text = await File(path).readAsString();
      final parsed = parseTreeJson(text);
      if (parsed == null) {
        _snack(tr('该文件不是有效的编制 JSON'));
        return;
      }
      final report = OrbatValidator.validate(parsed);
      setState(() {
        _jsonText = text;
        _jsonCtrl.text = text;
        _tree = parsed;
        _report = report;
        _pngPath = null;
        _svgPath = null;
        widget.settings.lastDir = File(path).parent.path;
        _history.clear();
        _dirty = false;
        _structureHq = null;
        _treeRevision++;
        _step = 1;
      });
      await widget.settings.save();
      _appendLog(
        '已载入 ${File(path).uri.pathSegments.last}：${parsed.count} 节点，'
        '红牌 ${report.redCount}，软警告 ${report.warnCount}',
      );
    } catch (e) {
      _snack('读取失败：$e');
    }
  }

  /// 释放随包示例到用户可访问的目录（已存在则跳过）：
  /// 桌面 → exe 同级 `编制JSON\`；安卓 → `Download/orbat_samples/`。
  Future<void> _ensureBundledSample() async {
    try {
      final String raw =
          await rootBundle.loadString('assets/samples/$kSampleFileName');
      final String dir = Platform.isAndroid ? kAndroidSampleDir : desktopSampleDir;
      final File f = File('$dir${Platform.pathSeparator}$kSampleFileName');
      if (await f.exists()) return;
      await Directory(dir).create(recursive: true);
      await f.writeAsString(raw, flush: true);
      AppLogger.instance.info('app', '内置示例已释放: ${f.path}');
    } catch (e) {
      AppLogger.instance.warn('app', '释放内置示例失败: $e');
    }
  }

  Future<void> _openJson() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
      dialogTitle: '打开编制 JSON',
      // 桌面：默认打开内置示例目录，用户删了示例也不影响（目录不存在则走系统默认）。
      initialDirectory: samplePickerInitialDir,
    );
    if (result == null || result.files.isEmpty) return;
    final path = result.files.single.path;
    if (path == null) return;
    await _loadJsonFile(path);
  }

  Future<void> _generate() async {
    if (_busy) return;
    if (widget.settings.apiKey.trim().isEmpty) {
      _snack(
        widget.settings.mode == 2
            ? tr('模式三由外部 Agent 识图，本软件不配 Key；要在界面识图请切到模式一/二并填写 Key')
            : tr('请先在右上角设置里填写 API Key'),
      );
      return;
    }
    if (_inputMode == InputMode.textOnly && _textCtrl.text.trim().isEmpty) {
      _snack(tr('纯文本模式：请先粘贴或输入编制资料'));
      return;
    }
    if (_inputMode == InputMode.material &&
        _image == null &&
        _textCtrl.text.trim().isEmpty) {
      _snack(tr('请先选择资料图片，或在补充说明里填写内容'));
      return;
    }
    if (_inputMode == InputMode.material &&
        _image == null &&
        _textCtrl.text.trim().isEmpty) {
      _snack(tr('请先选择一张编制图，或输入文字资料'));
      return;
    }

    AppLogger.instance.section('生成编制');
    AppLogger.instance.info(
      'ui',
      '生成: image=${_image?.path ?? "无"} '
          'text=${_textCtrl.text.trim().length}字',
    );
    setState(() {
      _busy = true;
      _tree = null;
      _report = null;
      _pngPath = null;
      _svgPath = null;
    });

    final pipeline = OrbatPipeline(
      apiKey: widget.settings.apiKey.trim(),
      model: widget.settings.model,
      renderScriptPath: widget.settings.renderScriptPath,
      apiBaseUrl: widget.settings.apiBaseUrl,
      whiteBackground: widget.settings.whiteBackground,
      forceChinese: widget.settings.forceChinese,
      preferredCommandLevels: widget.settings.commandLevels,
    );

    try {
      final useImage = _inputMode == InputMode.material && _image != null;
      final result = useImage
          ? await pipeline.fromImage(
              _image!,
              extraText:
                  _textCtrl.text.trim().isEmpty ? null : _textCtrl.text.trim(),
              onStage: _onStage,
            )
          : await pipeline.fromText(_textCtrl.text.trim(), onStage: _onStage);

      if (result.tree == null) {
        _appendLog('生成失败：${result.error ?? "未知错误"}');
        _snack('生成失败：${result.error ?? "未知错误"}');
        return;
      }

      setState(() {
        _tree = result.tree;
        _report = result.report;
        _jsonText = result.rawJson ?? '';
        _jsonCtrl.text = _jsonText;
        _history.clear();
        _dirty = false;
        _treeRevision++;
        _step = 1;
      });
      _appendLog(
        '生成完成：${result.tree!.count} 节点，'
        '红牌 ${result.report?.redCount ?? 0}，'
        '修复 ${result.repairRounds} 轮，${result.elapsed.inSeconds}s',
      );
    } catch (e) {
      _appendLog('异常：$e');
      _snack('异常：$e');
    } finally {
      setState(() => _busy = false);
    }
  }

  void _onStage(String stage, String detail) {
    setState(() => _stage = '$stage · $detail');
    _appendLog('$stage: $detail');
  }

  /// 渲染脚本输出里的阶段标记 → (显示名, 进度)
  /// 顺序敏感：先匹配到的生效。进度只增不减，避免心跳行把进度往回拉。
  static const Map<String, (String, double)> _stageMap = {
    '[client] 出图开始': ('准备', 0.02),
    '[client] 使用 node': ('检查运行环境', 0.05),
    '[client] 渲染脚本': ('检查运行环境', 0.06),
    '[stage] 启动浏览器': ('启动浏览器', 0.08),
    '[stage] 浏览器就绪': ('浏览器已就绪', 0.16),
    '[stage] 连接调试通道': ('连接调试通道', 0.22),
    '[stage] 打开渲染站点': ('打开渲染站点', 0.28),
    '[stage] 等待站点初始化': ('等待站点初始化', 0.34),
    '[wait] 站点初始化 就绪': ('站点已就绪', 0.50),
    '[stage] 导入编制数据': ('导入编制数据', 0.54),
    '[wait] 画布渲染 就绪': ('画布渲染完成', 0.68),
    '[stage] 统计渲染结果': ('统计渲染结果', 0.74),
    'SVG_META': ('整理 SVG 结构', 0.82),
    '[stage] 导出 SVG': ('导出 SVG', 0.86),
    'SVG_FILE': ('SVG 已导出', 0.90),
    '[stage] 截图导出 PNG': ('截图导出 PNG', 0.92),
    'PNG_FILE': ('PNG 已导出', 0.98),
    '[stage] 完成': ('完成', 1.0),
  };

  /// 这些是站点渲染器的固有噪音，对判断进度无用，界面上滤掉
  /// （完整日志仍会写进 %APPDATA%\OrbatGenerator\logs\render-*.log）
  static bool _isNoisyLine(String line) {
    final t = line.trimLeft();
    return t.startsWith('[warning]') ||
        t.contains('Unable to load glyph range') ||
        t.startsWith('[pageerror]') ||
        t.startsWith('at ') ||
        t.startsWith('--- browser log ---') ||
        t.contains('临时 profile 没删掉');
  }

  void _onRenderLog(String line) {
    if (!mounted) return;
    setState(() {
      if (!_isNoisyLine(line)) {
        _renderLog.add(line);
        if (_renderLog.length > 300) _renderLog.removeAt(0);
      }

      for (final e in _stageMap.entries) {
        if (line.contains(e.key)) {
          _renderStageName = e.value.$1;
          if (e.value.$2 > _renderProgress) _renderProgress = e.value.$2;
          break;
        }
      }
      // 等待心跳（[wait] xxx 等待中 25s / 120s）不改阶段，但会进日志，用户能看到在动
    });
  }

  /// 「海报风（实验）」：本地 Flutter 渲染，白底 PNG 2×，含标题/图例/页脚。
  Future<void> _renderPoster() async {
    if (_busy) return;
    final tree = parseTreeJson(_jsonText) ?? _tree;
    if (tree == null) {
      _snack(tr('还没有可出图的编制数据'));
      return;
    }
    // 无头模式（--poster --out …）：不弹窗、不提示、不落 JSON 副本，写完即退出。
    final bool headless = widget.posterOutPath != null &&
        widget.posterOutPath!.trim().isNotEmpty;
    final String? hq = headless ? widget.posterHq : _structureHq;
    setState(() {
      _busy = true;
      _step = 2;
      _renderStageName = '本地出图';
      _renderProgress = 0.15;
      _renderElapsed = Duration.zero;
    });
    _appendLog('本地出图开始（海报风，${widget.posterScale}× 白底）…');
    try {
      final cap = await _capturePosterPng(
        tree,
        withDialog: !headless,
        scaleOverride: headless ? widget.posterScale : null,
        hqName: hq,
      );
      final String base = _defaultOutputBase();
      // 与线上模式对齐：勾了 JSON 就一起落盘（编辑页内容为准）。无头输出不写。
      if (!headless && widget.settings.emitJson) {
        final String jsonPath = '$base.json';
        await File(jsonPath).writeAsString(
          _jsonText.isNotEmpty ? _jsonText : normalizeTreeJson(tree),
        );
        _appendLog('JSON 已保存：$jsonPath');
      }
      final String path = headless ? widget.posterOutPath!.trim() : '$base.png';
      await File(path).writeAsBytes(cap.bytes);
      if (mounted) {
        setState(() {
          _pngPath = path;
          // 本地海报只产 PNG；SVG 是线上兼容模式才有的产物。
          _svgPath = null;
          _dirty = false;
          _step = 2;
          _renderProgress = 1.0;
          _renderStageName = '完成';
        });
        if (!headless) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              behavior: SnackBarBehavior.floating,
              duration: const Duration(seconds: 12),
              content: Text('已保存：$path'),
              action: SnackBarAction(
                label: tr('打开文件夹'),
                onPressed: _openArchiveDir,
              ),
            ),
          );
        }
      }
      _appendLog('本地出图 PNG：$path（${cap.width}×${cap.height}）');
      if (widget.exitAfterPoster) exit(0);
    } catch (e) {
      if (mounted) {
        setState(() => _renderStageName = '失败');
      }
      _appendLog('出图失败：$e');
      if (!headless) _snack('海报出图失败：$e');
      if (widget.exitAfterPoster) exit(2);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 本地海报渲染核心：算尺寸 → 离屏 Overlay 绘制 → 截图 PNG（2×，白底）。
  ///
  /// 主出图与自检冒烟共用；只做渲染不落盘，由调用方决定写文件还是校验。
  Future<({Uint8List bytes, int width, int height})> _capturePosterPng(
    OrbatNode tree, {
    bool withDialog = true,
    double? scaleOverride,
    String? hqName,
  }) async {
    // 预热军标，避免截图时图片还没解码。
    for (final String asset in kBattleOrderSymbolAssets.values) {
      await precacheImage(AssetImage(asset), context);
    }
    // 先算出海报自然尺寸，再按视口等比缩小到一个能完整绘制的框里；
    // 截图时用更高的 pixelRatio 补回分辨率（等价于 2× 自然尺寸）。
    final Size content = posterContentSize(tree, hqName: hqName);
    const double maxW = 1400;
    const double maxH = 900;
    final double s = math.min(
      1.0,
      math.min(maxW / content.width, maxH / content.height),
    );
    final double boxW = content.width * s;
    final double boxH = content.height * s;
    final GlobalKey key = GlobalKey();
    final OverlayEntry entry = OverlayEntry(
      builder: (_) => Positioned(
        left: 0,
        top: 0,
        child: RepaintBoundary(
          key: key,
          child: SizedBox(
            width: boxW,
            height: boxH,
            child: FittedBox(
              fit: BoxFit.contain,
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: content.width,
                height: content.height,
                child: Material(
                  color: Colors.white,
                  child: PosterExportView(root: tree, hqName: hqName),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    Overlay.of(context, rootOverlay: true).insert(entry);
    BuildContext? dialogCtx;
    try {
      if (withDialog) {
        unawaited(showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (BuildContext c) {
            dialogCtx = c;
            return AlertDialog(
              content: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2.4),
                  ),
                  const SizedBox(width: 14),
                  Text(tr('正在渲染海报…')),
                ],
              ),
            );
          },
        ));
        await Future<void>.delayed(const Duration(milliseconds: 600));
      } else {
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
      final RenderRepaintBoundary? boundary =
          key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) throw StateError('布局未完成');
      final Size sz = boundary.size;
      // 目标 2× 自然尺寸；内容很大时按总像素上限（约 40MP）回退。
      double ratio = (scaleOverride ?? 2.0) / s;
      ratio =
          math.min(ratio, math.sqrt(40e6 / math.max(1, sz.width * sz.height)));
      ratio = ratio.clamp(1.0, 6.0);
      final ui.Image image = await boundary.toImage(pixelRatio: ratio);
      final ByteData? data =
          await image.toByteData(format: ui.ImageByteFormat.png);
      final int outW = (sz.width * ratio).round();
      final int outH = (sz.height * ratio).round();
      image.dispose();
      if (data == null) throw StateError('PNG 编码为空');
      return (bytes: data.buffer.asUint8List(), width: outW, height: outH);
    } finally {
      entry.remove();
      final BuildContext? c = dialogCtx;
      if (c != null && c.mounted) Navigator.of(c).pop();
    }
  }

  Future<void> _render() async {
    if (_busy) return;
    // 文本优先：用户在 JSON 编辑页改过就以改后的为准
    final tree = parseTreeJson(_jsonText) ?? _tree;
    if (tree == null) {
      _snack(tr('还没有可出图的编制数据'));
      return;
    }
    // 安卓走 WebView 线上渲染，不需要本地渲染脚本
    if (!Platform.isAndroid &&
        widget.settings.renderScriptPath.trim().isEmpty) {
      _snack(tr('请在设置里指定渲染脚本 render_orbat.js 的路径'));
      return;
    }

    setState(() {
      _busy = true;
      _rendering = true;
      _renderStageName = '准备';
      _renderProgress = 0.01;
      _renderElapsed = Duration.zero;
      _renderLog.clear();
      _lastRenderLogPath = null;
      _step = 2;
      if (MediaQuery.of(context).size.width < 640) _mobilePane = 2;
    });

    final watch = Stopwatch()..start();
    _renderTicker?.cancel();
    _renderTicker = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!mounted) return;
      setState(() => _renderElapsed = watch.elapsed);
    });

    final pipeline = OrbatPipeline(
      apiKey: widget.settings.apiKey,
      renderScriptPath: widget.settings.renderScriptPath,
      apiBaseUrl: widget.settings.apiBaseUrl,
      whiteBackground: widget.settings.whiteBackground,
      forceChinese: widget.settings.forceChinese,
      preferredCommandLevels: widget.settings.commandLevels,
    );

    try {
      // 线上兼容出图：文件名加 -online，避免和本地主产物互相覆盖。
      final jsonBase = _defaultOutputBase();
      final base = _defaultOutputBase(suffix: '-online');
      final settings = widget.settings;
      // 产物开关：JSON 单独落盘（编辑页内容为准）
      String? savedJson;
      if (settings.emitJson) {
        final jsonPath = '$jsonBase.json';
        await File(jsonPath).writeAsString(
          _jsonText.isNotEmpty ? _jsonText : normalizeTreeJson(tree),
        );
        savedJson = jsonPath;
        _appendLog('JSON 已保存：$jsonPath');
      }

      // PNG 和 SVG 都不需要 → 跳过渲染，纯 JSON 模式
      if (!settings.emitPng && !settings.emitSvg) {
        _renderTicker?.cancel();
        setState(() {
          _pngPath = null;
          _svgPath = null;
          _renderProgress = 1.0;
          _renderStageName = '完成';
        });
        _appendLog('已按设置仅输出 JSON，跳过渲染');
        return;
      }

      final result = await pipeline.render(
        tree,
        outputBase: base,
        onStage: (s, d) => setState(() => _stage = '$s · $d'),
        onLog: _onRenderLog,
      );

      _renderTicker?.cancel();
      for (final notice in result.notices) {
        _appendLog(notice);
      }
      // SVG 不勾选 → 删掉渲染脚本生成的 SVG
      var svgPath = result.svgPath;
      if (result.ok && !settings.emitSvg && svgPath != null) {
        try {
          await File(svgPath).delete();
        } catch (_) {}
        svgPath = null;
      }
      // PNG 不勾选但 SVG 勾选 → 删掉 PNG（纯 SVG 模式）
      var pngPath = result.pngPath;
      if (result.ok && !settings.emitPng && pngPath != null) {
        try {
          await File(pngPath).delete();
        } catch (_) {}
        pngPath = null;
      }

      setState(() {
        _lastRenderLogPath = result.logPath;
        if (result.ok) {
          _pngPath = pngPath;
          _svgPath = svgPath;
          _renderProgress = 1.0;
          _renderStageName = '完成';
          _dirty = false;
        } else {
          _renderStageName = '失败';
        }
      });

      if (result.ok) {
        final saved = <String>[
          if (savedJson != null) 'JSON',
          if (pngPath != null) 'PNG',
          if (svgPath != null) 'SVG',
        ].join(' + ');
        AppLogger.instance.info(
          'ui',
          '出图完成: $saved @ ${settings.outputDir.isEmpty ? "默认目录" : settings.outputDir} (${result.elapsed.inSeconds}s)',
        );
        _appendLog('出图完成（$saved）：$base（${result.elapsed.inSeconds}s）');
        // 窄屏：出图完成后自动切到预览页，让用户直接看到图
        if (MediaQuery.of(context).size.width < 640) {
          setState(() => _mobilePane = 2);
        }
      } else {
        _appendLog('出图失败：${result.error}');
        _snack(tr('出图失败，详见下方日志'));
      }
    } catch (e) {
      _renderTicker?.cancel();
      setState(() => _renderStageName = '异常');
      _appendLog('出图异常：$e');
      _snack('出图异常：$e');
    } finally {
      setState(() => _busy = false);
    }
  }

  /// 输出基名（不含扩展名）。目录由 [outputDir] 决定：
  /// GUI 默认落在 exe 同级「输出文件存档\」，用户可通过「更改目录」改到别处。
  String _defaultOutputBase({String suffix = ''}) {
    final dir = outputDir;
    final name = _tree?.uniqueDesignation ?? '编制图';
    final safe = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final stamp = DateTime.now().toIso8601String().substring(0, 10);
    return '$dir/${stamp}_$safe$suffix';
  }

  /// GUI 输出目录：优先用户设置，否则 exe 同级「输出文件存档」。
  ///
  /// 设置里的目录若已失效（移动/删除过），尝试重建；重建失败才回退默认，
  /// 避免出图直接报「目录不存在」。
  String get outputDir {
    final d = widget.settings.outputDir.trim();
    if (d.isNotEmpty && ensureDirExists(d)) return d;
    return ensureArchiveDir();
  }

  /// 插件交接模式（安卓端 Agent 外挂）：
  /// Agent 把编制 JSON 放 Download/orbat_inbox/ → 这里一键批量
  /// 校验 + 出图 → 产物与报告写 orbat_outbox/ → Agent 取走结果。
  Future<void> _runPluginBridge() async {
    if (!Platform.isAndroid || widget.settings.mode != 2 || _busy) return;
    const channel = MethodChannel('orbat/storage');
    bool granted = false;
    try {
      granted =
          await channel.invokeMethod<bool>('isManageStorageGranted') ?? false;
    } catch (_) {}
    if (!granted) {
      try {
        await channel.invokeMethod('requestManageStorage');
      } catch (_) {}
      _snack(tr('请授予存储权限（Android 11+ 为「所有文件访问」）后，返回再点一次「插件处理」'));
      return;
    }
    PluginBridge.ensureDirs();
    final files = await PluginBridge.scanInbox();
    if (files.isEmpty) {
      _snack(tf('交接目录没有待处理 JSON：{p}', {'p': PluginBridge.inboxDir}));
      return;
    }
    if (_busy) return;
    _renderTicker?.cancel();
    final Stopwatch pluginWatch = Stopwatch()..start();
    setState(() {
      _busy = true;
      _stage = tf('插件处理中：{n} 个文件', {'n': files.length});
      _rendering = true;
      _renderStageName = '插件处理：准备';
      _renderProgress = 0.01;
      _renderElapsed = Duration.zero;
      _renderLog.clear();
      if (MediaQuery.of(context).size.width < 640) _mobilePane = 2;
    });
    _renderTicker = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!mounted) return;
      setState(() => _renderElapsed = pluginWatch.elapsed);
    });
    final pipeline = OrbatPipeline(
      apiKey: widget.settings.apiKey,
      renderScriptPath: widget.settings.renderScriptPath,
      apiBaseUrl: widget.settings.apiBaseUrl,
      whiteBackground: widget.settings.whiteBackground,
      forceChinese: widget.settings.forceChinese,
      preferredCommandLevels: widget.settings.commandLevels,
    );
    int okCount = 0;
    int renderOk = 0;
    final String runId = PluginBridge.newRunId();
    final String triggerAt = DateTime.now().toIso8601String();
    final List<Map<String, dynamic>> fileSummaries = <Map<String, dynamic>>[];
    // 状态信号：Agent 根据 runId/state 判断本次，不再被旧 lastRun 误导。
    await PluginBridge.writeStatus({
      'state': 'queued',
      'runId': runId,
      'triggerAt': triggerAt,
      'total': files.length,
      'done': 0,
      'files': <Map<String, dynamic>>[],
    });
    try {
      var done = 0;
      for (final f in files) {
        if (mounted) {
          setState(() {
            _renderProgress = 0.01;
            _renderStageName =
                '插件处理：${f.path.split(Platform.pathSeparator).last}';
            _renderLog.clear();
          });
        }
        final r = await PluginBridge.processOne(
          f,
          (nj, ob) => pipeline.render(parseTreeJson(nj)!, outputBase: ob),
          runId: runId,
          commandLevelsOverride: widget.settings.commandLevels,
        );
        done++;
        final Map<String, dynamic> renderMap =
            (r['render'] as Map?)?.cast<String, dynamic>() ??
                <String, dynamic>{};
        final Map<String, dynamic> summary = <String, dynamic>{
          'file': r['file'],
          'runId': runId,
          'ok': r['ok'] == true,
          'red': (r['red'] as List?)?.length ?? 0,
          'render': renderMap['ok'] == true,
          'deliverable': r['deliverable'] == true,
          'png': renderMap['png'],
          'svg': renderMap['svg'],
          'report': r['reportPath'],
        };
        fileSummaries.add(summary);
        if (summary['ok'] == true) okCount++;
        if (summary['deliverable'] == true) renderOk++;
        await PluginBridge.writeStatus({
          'state': 'running',
          'runId': runId,
          'triggerAt': triggerAt,
          'total': files.length,
          'done': done,
          'current': r['file'],
          'files': fileSummaries,
        });
        _appendLog(
          tf('插件处理 {f}：校验{v}，出图{g}', {
            'f': r['file'],
            'v': summary['ok'] == true
                ? tr('通过（红牌 0）')
                : '${tr('红牌')} ${summary['red']}',
            'g': summary['deliverable'] == true ? tr('可交付') : tr('未交付'),
          }),
        );
      }
      _snack(
        tf('插件处理完成：{n} 个，校验通过 {ok}，可交付 {g}，产物在 orbat_outbox', {
          'n': files.length,
          'ok': okCount,
          'g': renderOk,
        }),
      );
      // 有“校验通过但渲染未交付”的文件时，把日志尾部也给 Agent。
      final bool hasRenderProblem = fileSummaries.any(
        (Map<String, dynamic> f) => f['ok'] == true && f['deliverable'] != true,
      );
      final diag =
          hasRenderProblem ? await PluginBridge.writeDiagnostics(runId) : null;
      await PluginBridge.writeStatus({
        'state': 'done',
        'runId': runId,
        'triggerAt': triggerAt,
        'finishedAt': DateTime.now().toIso8601String(),
        'total': files.length,
        'done': done,
        'validated': okCount,
        'rendered': renderOk,
        'files': fileSummaries,
        if (diag != null) 'log': diag.path,
        if (diag != null) 'logTail': diag.tail,
        'lastRun': {
          'runId': runId,
          'total': files.length,
          'validated': okCount,
          'rendered': renderOk,
          'finishedAt': DateTime.now().toIso8601String(),
        },
      });
    } catch (e) {
      _appendLog('插件处理异常：$e');
      _snack('插件处理异常：$e');
      final diag = await PluginBridge.writeDiagnostics(runId);
      try {
        await PluginBridge.writeStatus({
          'state': 'failed',
          'runId': runId,
          'triggerAt': triggerAt,
          'finishedAt': DateTime.now().toIso8601String(),
          'total': files.length,
          'done': fileSummaries.length,
          'files': fileSummaries,
          'error': '$e',
          if (diag != null) 'log': diag.path,
          if (diag != null) 'logTail': diag.tail,
        });
      } catch (_) {}
    } finally {
      _renderTicker?.cancel();
      if (mounted) {
        setState(() {
          _busy = false;
          _rendering = false;
          _renderProgress = 0;
          _renderStageName = '准备';
        });
      }
    }
  }

  /// 导出 Agent 工作流提示词到 Download/orbat_docs/（模式三 · 安卓端）
  Future<void> _exportAgentPrompts() async {
    if (!Platform.isAndroid) return;
    try {
      final path = await PluginBridge.exportPrompts();
      _snack(tf('提示词已导出：{p}', {'p': path}));
      _appendLog('Agent 提示词已导出：$path');
    } catch (e) {
      _snack('导出失败：$e');
    }
  }

  Future<void> _exportJson() async {
    if (_jsonText.trim().isEmpty) {
      _snack(tr('还没有 JSON 可导出'));
      return;
    }
    final path = await FilePicker.platform.saveFile(
      dialogTitle: '导出编制 JSON',
      fileName: '${_tree?.uniqueDesignation ?? "编制图"}.json',
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    if (path == null) return;
    await File(path).writeAsString(_jsonText);
    _appendLog('JSON 已导出：$path');
    _snack(tr('已导出 JSON'));
  }

  Future<void> _exportPng() async {
    final src = _pngPath;
    if (src == null || !File(src).existsSync()) {
      _snack(tr('还没有出图，先点「出图」'));
      return;
    }
    final path = await FilePicker.platform.saveFile(
      dialogTitle: '导出 PNG',
      fileName: '${_tree?.uniqueDesignation ?? "编制图"}.png',
      type: FileType.custom,
      allowedExtensions: ['png'],
    );
    if (path == null) return;
    await File(src).copy(path);
    _appendLog('PNG 已导出：$path');
    _snack(tr('已导出 PNG'));
  }

  /// 一键复制 PNG 到系统剪贴板。
  ///
  /// 首选原生通道：同时写「文件引用(CF_HDROP)」和「位图(CF_DIB)」，
  /// 因此粘到微信/QQ 是图片、粘到资源管理器是文件、粘到 Word 是图。
  /// 原生不可用时退回 PowerShell 的 Set-Clipboard（仅文件引用）。
  Future<void> _copyPng() async {
    final src = _pngPath;
    if (src == null || !File(src).existsSync()) {
      _snack(tr('还没有出图，先点「出图」'));
      return;
    }
    try {
      const ch = MethodChannel('orbat/clipboard');
      final ok = await ch.invokeMethod<bool>('copyImageFile', {'path': src});
      if (ok == true) {
        _appendLog('PNG 已复制到剪贴板：$src');
        _snack(tr('已复制 PNG，可直接粘贴到微信 / 文档'));
        return;
      }
      _appendLog('原生剪贴板返回失败，改用 PowerShell 兜底');
    } catch (e) {
      _appendLog('原生剪贴板不可用（$e），改用 PowerShell 兜底');
    }
    try {
      // 用环境变量传路径，彻底避开引号/中文转义问题
      final r = await Process.run(
        'powershell',
        [
          '-NoProfile',
          '-STA',
          '-Command',
          r'Set-Clipboard -LiteralPath $env:ORBAT_CLIP',
        ],
        environment: {'ORBAT_CLIP': src},
      );
      if (r.exitCode == 0) {
        _snack(tr('已复制 PNG 文件，可直接粘贴'));
        return;
      }
    } catch (e) {
      _appendLog('PowerShell 复制失败：$e');
    }
    // 最后兜底：至少把路径给出去，用户能自己找到文件
    await Clipboard.setData(ClipboardData(text: src));
    _snack('复制图片失败，已复制文件路径：$src');
  }

  /// 切换「全中文输出」并持久化（默认勾选；不勾选则保留原文称号/番号）
  Future<void> _toggleForceChinese() async {
    setState(
      () => widget.settings.forceChinese = !widget.settings.forceChinese,
    );
    await widget.settings.save();
    AppLogger.instance.info(
      'ui',
      '全中文输出: ${widget.settings.forceChinese ? "开" : "关（保留原文）"}',
    );
  }

  /// 打开「输出文件存档」目录（不存在则先创建）
  Future<void> _openArchiveDir() async {
    final dir = outputDir;
    try {
      ensureDirExists(dir);
      await Process.run('explorer', [dir]);
    } catch (e) {
      _snack('打开失败：$e');
    }
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating),
    );
  }

  Future<void> _openLogDir() async {
    final dir = AppLogger.instance.logDirPath;
    if (dir == null) {
      _snack(tr('日志未启用（目录不可写）'));
      return;
    }
    try {
      await Process.run('explorer', [dir]);
    } catch (e) {
      _snack('打开失败：$e');
    }
  }

  Future<void> _exportLog() async {
    final src = AppLogger.instance.currentLogPath;
    if (src == null || !File(src).existsSync()) {
      _snack(tr('当前还没有日志文件'));
      return;
    }
    try {
      final out = await FilePicker.platform.saveFile(
        dialogTitle: '导出本次日志',
        fileName: 'orbat-log-${DateTime.now().millisecondsSinceEpoch}.log',
        type: FileType.custom,
        allowedExtensions: ['log', 'txt'],
      );
      if (out == null) return;
      await File(src).copy(out);
      AppLogger.instance.info('ui', '日志已导出: $out');
      _snack('已导出到 $out');
    } catch (e) {
      _snack('导出失败：$e');
    }
  }

  Future<void> _copyDiagnostics() async {
    final tree = _tree;
    final buf = StringBuffer()
      ..writeln('版本: $kAppVersion')
      ..writeln('时间: ${DateTime.now()}')
      ..writeln('日志文件: ${AppLogger.instance.currentLogPath ?? "未启用"}')
      ..writeln('快照目录: ${AppLogger.instance.snapshotDirPath ?? "-"}')
      ..writeln('模型: ${widget.settings.model}')
      ..writeln('API Key: ${AppLogger.keyFingerprint(widget.settings.apiKey)}')
      ..writeln(
        '当前树: ${tree == null ? "无" : "${tree.count} 节点 / 层级 ${tree.maxDepth}"}',
      )
      ..writeln('最近出图: ${_pngPath ?? "无"}')
      ..writeln('最近SVG: ${_svgPath ?? "无"}');
    await Clipboard.setData(ClipboardData(text: buf.toString()));
    _snack(tr('诊断信息已复制到剪贴板'));
  }

  /// JSON 编辑页是否有未应用的改动
  bool get _jsonDirty {
    final tree = _tree;
    if (tree == null) return false;
    final cur = _jsonText.trim();
    if (cur.isEmpty) return false;
    return cur != normalizeTreeJson(tree).trim();
  }

  /// 重置到初始状态：清空当前图片、编制树、出图结果和日志面板。
  ///
  /// 说明：曾尝试做「一键重启进程」，但不可行——Flutter 应用加载
  /// `flutter_windows.dll` 和 `data/` 时依赖**工作目录**，而 detached 启动的子进程
  /// 拿不到正确的 cwd（Windows 的 DLL 搜索顺序包含当前目录），
  /// 会在 Dart 代码执行之前就崩溃，因此无法在进程内自行修复。
  /// 换新版本时请关闭窗口后重新双击「启动.exe」。
  Future<void> _resetApp() async {
    if (_busy) return;

    if (_jsonDirty) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr('有未保存的修改')),
          content: Text(tr('JSON 编辑页的内容还没点「应用」，重置后会丢失。\n继续吗？')),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('取消')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr('继续重置')),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }

    AppLogger.instance.info('ui', '用户重置到初始状态');
    setState(() {
      _tree = null;
      _report = null;
      _image = null;
      _jsonText = '';
      _jsonCtrl.clear();
      _pngPath = null;
      _log.clear();
      _stage = tr('就绪');
    });
    _appendLog('已重置到初始状态（换新版本请关闭窗口后重新打开）');
  }

  /// 查看最近一次 API 对话：完整 prompt + 模型输出（观察/JSON/自检）+ 思考链 + 用量
  Future<void> _showConversation() async {
    final conv = DeepSeekClient.lastConversation;
    if (conv == null || conv.isEmpty) {
      _snack(tr('还没有 API 调用记录，先生成一次编制'));
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        final content = (conv['content'] ?? '').toString();
        final reasoning = (conv['reasoning'] ?? '').toString();

        // 从三段式输出里拆出 <观察> / <json> / <自检>
        String section(String tag) {
          final m = RegExp('<$tag>([\\s\\S]*?)</$tag>').firstMatch(content);
          return m?.group(1)?.trim() ?? '';
        }

        final observation = section('观察');
        final jsonPart = section('json');
        final selfCheck = section('自检');
        final hasSections = observation.isNotEmpty || jsonPart.isNotEmpty;

        final inTok = conv['inTok'] ?? 0;
        final outTok = conv['outTok'] ?? 0;
        final ms = conv['ms'] ?? 0;

        Widget codeBlock(String text) => Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: theme.dividerColor),
              ),
              child: SelectableText(
                text.isEmpty ? '（空）' : text,
                style: const TextStyle(
                  fontSize: 12,
                  fontFamily: 'Consolas',
                  height: 1.4,
                ),
              ),
            );

        Widget label(String text) => Padding(
              padding: const EdgeInsets.only(bottom: 6, top: 2),
              child: Text(text, style: theme.textTheme.titleSmall),
            );

        return Dialog(
          child: SizedBox(
            width: 780,
            height: 620,
            child: Column(
              children: [
                // 标题栏：模型 + token + 耗时
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
                  child: Row(
                    children: [
                      Icon(
                        Icons.chat_bubble_outline,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        tr('最近一次 API 对话'),
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(width: 12),
                      Text(
                        '${conv['model']} · 入 $inTok / 出 $outTok token · '
                        '${(ms / 1000).toStringAsFixed(1)}s · ${conv['finish']}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.hintColor,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        tooltip: tr('复制完整响应'),
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: content));
                          _snack(tr('已复制完整响应'));
                        },
                        icon: const Icon(Icons.copy_all_outlined, size: 18),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(ctx),
                        icon: const Icon(Icons.close, size: 18),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: DefaultTabController(
                    // tab 数必须与下面 TabBar 的 tabs 一致：
                    // 三段(观察/json/自检) + 完整响应 + Prompt + 可选思考链
                    length: (hasSections ? 3 : 0) +
                        2 +
                        (reasoning.isNotEmpty ? 1 : 0),
                    child: Column(
                      children: [
                        TabBar(
                          tabs: [
                            if (hasSections) ...[
                              const Tab(text: '观察(思考)'),
                              const Tab(text: 'JSON'),
                              const Tab(text: '自检'),
                            ],
                            const Tab(text: '完整响应'),
                            if (reasoning.isNotEmpty) const Tab(text: '思考链'),
                            const Tab(text: 'Prompt'),
                          ],
                        ),
                        Expanded(
                          child: TabBarView(
                            children: [
                              if (hasSections) ...[
                                SingleChildScrollView(
                                  padding: const EdgeInsets.all(14),
                                  child: codeBlock(observation),
                                ),
                                SingleChildScrollView(
                                  padding: const EdgeInsets.all(14),
                                  child: codeBlock(jsonPart),
                                ),
                                SingleChildScrollView(
                                  padding: const EdgeInsets.all(14),
                                  child: codeBlock(selfCheck),
                                ),
                              ],
                              SingleChildScrollView(
                                padding: const EdgeInsets.all(14),
                                child: codeBlock(content),
                              ),
                              if (reasoning.isNotEmpty)
                                SingleChildScrollView(
                                  padding: const EdgeInsets.all(14),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        tr(
                                          '模型原生思考链（reasoning_content）：'
                                          '仅 deepseek-reasoner 等模型会产生；'
                                          'deepseek-flash 默认关闭，此栏通常为空。',
                                        ),
                                        style: TextStyle(fontSize: 11),
                                      ),
                                      const SizedBox(height: 8),
                                      codeBlock(reasoning),
                                    ],
                                  ),
                                ),
                              SingleChildScrollView(
                                padding: const EdgeInsets.all(14),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    label('System Prompt'),
                                    codeBlock(
                                      (conv['system'] ?? '').toString(),
                                    ),
                                    const SizedBox(height: 12),
                                    label('User Prompt'),
                                    codeBlock((conv['user'] ?? '').toString()),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// API 用量面板
  Future<void> _showUsage() async {
    final summary = await UsageStore.summary();
    final recent = await UsageStore.recent(limit: 20);
    if (!mounted) return;

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        Widget row(String k, String v, {Color? color}) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  SizedBox(
                    width: 110,
                    child: Text(k, style: theme.textTheme.bodySmall),
                  ),
                  Text(
                    v,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: color,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            );

        return AlertDialog(
          title: Text(tr('API 用量')),
          content: SizedBox(
            width: _dialogW(560),
            height: 460,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr('今日'), style: theme.textTheme.titleSmall),
                const SizedBox(height: 4),
                row('调用次数', '${summary.todayCalls} 次'),
                row('输入 token', _fmt(summary.todayIn)),
                row('输出 token', _fmt(summary.todayOut)),
                row(
                  '合计 token',
                  _fmt(summary.todayTokens),
                  color: theme.colorScheme.primary,
                ),
                const Divider(height: 20),
                Text(tr('本月'), style: theme.textTheme.titleSmall),
                const SizedBox(height: 4),
                row('调用次数', '${summary.monthCalls} 次'),
                row(
                  '合计 token',
                  _fmt(summary.monthTokens),
                  color: theme.colorScheme.primary,
                ),
                const Divider(height: 20),
                Text(
                  '最近 ${recent.length} 次调用',
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: 6),
                Expanded(
                  child: recent.isEmpty
                      ? Center(
                          child: Text(
                            tr('还没有调用记录'),
                            style: TextStyle(color: theme.hintColor),
                          ),
                        )
                      : ListView.builder(
                          itemCount: recent.length,
                          itemBuilder: (_, i) {
                            final e = recent[i];
                            final t = e.time;
                            final ts = '${t.month.toString().padLeft(2, '0')}-'
                                '${t.day.toString().padLeft(2, '0')} '
                                '${t.hour.toString().padLeft(2, '0')}:'
                                '${t.minute.toString().padLeft(2, '0')}';
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 2),
                              child: Row(
                                children: [
                                  SizedBox(
                                    width: 88,
                                    child: Text(
                                      ts,
                                      style: const TextStyle(fontSize: 11),
                                    ),
                                  ),
                                  SizedBox(
                                    width: 72,
                                    child: Text(
                                      e.scene,
                                      style: const TextStyle(fontSize: 11),
                                    ),
                                  ),
                                  Expanded(
                                    child: Text(
                                      'in ${_fmt(e.promptTokens)} / out ${_fmt(e.completionTokens)}',
                                      style: const TextStyle(fontSize: 11),
                                    ),
                                  ),
                                  Text(
                                    '${(e.ms / 1000).toStringAsFixed(1)}s',
                                    style: const TextStyle(fontSize: 11),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: ctx,
                  builder: (c2) => AlertDialog(
                    title: Text(tr('清空统计？')),
                    content: Text(tr('会删除本机保存的全部用量记录，不可恢复。')),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(c2, false),
                        child: Text(tr('取消')),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(c2, true),
                        child: Text(tr('清空')),
                      ),
                    ],
                  ),
                );
                if (ok == true) {
                  await UsageStore.clear();
                  if (ctx.mounted) Navigator.pop(ctx);
                }
              },
              child: Text(tr('清空统计')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(tr('关闭')),
            ),
          ],
        );
      },
    );
  }

  String _fmt(int n) {
    if (n < 1000) return '$n';
    if (n < 1000000) return '${(n / 1000).toStringAsFixed(1)}k';
    return '${(n / 1000000).toStringAsFixed(2)}M';
  }

  /// 自检：军标素材（57 类）全部可从包里读出且非空。
  Future<CheckItem> _checkSymbolAssets() async {
    final entries = kBattleOrderSymbolAssets.entries.toList();
    final bad = <String>[];
    for (final e in entries) {
      try {
        final ByteData d = await rootBundle.load(e.value);
        if (d.lengthInBytes < 64) bad.add(e.key);
      } catch (_) {
        bad.add(e.key);
      }
    }
    return CheckItem(
      name: tr('军标素材'),
      ok: bad.isEmpty,
      detail: bad.isEmpty
          ? tf('{n} 类素材全部可读', {'n': entries.length})
          : '缺失 ${bad.length}/${entries.length}：${bad.take(5).join("、")}',
      fix: bad.isEmpty ? null : tr('重新安装或解压完整素材包'),
    );
  }

  /// 自检：用内置样例算一次海报布局，确认尺寸是正数且有限。
  Future<CheckItem> _checkPosterLayout() async {
    final String name = tr('海报布局');
    try {
      final String raw =
          await rootBundle.loadString('assets/test/smoke_orbat.json');
      final OrbatNode? tree = parseTreeJson(raw);
      if (tree == null) throw StateError('内置样例 JSON 无法解析');
      final Size sz = posterContentSize(tree, hqName: null);
      final bool ok = sz.width.isFinite &&
          sz.height.isFinite &&
          sz.width > 0 &&
          sz.height > 0;
      return CheckItem(
        name: name,
        ok: ok,
        detail: ok
            ? '${sz.width.round()}×${sz.height.round()}（${tree.count} 节点样例）'
            : '布局尺寸非法：${sz.width}×${sz.height}',
        fix: ok ? null : tr('检查内置样例 JSON 或布局代码'),
      );
    } catch (e) {
      return CheckItem(
        name: name,
        ok: false,
        detail: '异常：$e',
        fix: tr('检查内置样例 JSON 或布局代码'),
      );
    }
  }

  /// 自检：本地海报冒烟——内置样例真渲染一张 PNG，检查签名/尺寸/非空白。
  ///
  /// 离线、不调站点、不耗 API 额度；覆盖「素材 + 布局 + 离屏绘制 + 截图」整条主链路。
  Future<CheckItem> _localPosterSmoke() async {
    final String name = tr('本地出图冒烟');
    final sw = Stopwatch()..start();
    try {
      final String raw =
          await rootBundle.loadString('assets/test/smoke_orbat.json');
      final OrbatNode? tree = parseTreeJson(raw);
      if (tree == null) throw StateError('内置样例 JSON 无法解析');
      final cap = await _capturePosterPng(tree, withDialog: false);
      final RenderQuality q =
          inspectPngQuality(cap.bytes, whiteBackground: true);
      final int ms = sw.elapsedMilliseconds;
      if (!q.ok) {
        return CheckItem(
          name: name,
          ok: false,
          detail: 'PNG 校验失败：${q.detail}',
          fix: tr('查看日志后重试；仍失败请反馈'),
        );
      }
      return CheckItem(
        name: name,
        ok: true,
        detail: tf(
          '{ms}ms 出图成功，PNG {w}×{h}，{kb}KB',
          {
            'ms': ms,
            'w': q.width,
            'h': q.height,
            'kb': (cap.bytes.length / 1024).round(),
          },
        ),
      );
    } catch (e) {
      return CheckItem(
        name: name,
        ok: false,
        detail: '异常：$e',
        fix: tr('查看日志后重试；仍失败请反馈'),
      );
    }
  }

  /// 一键环境自检
  ///
  /// [markFirstRun] 首次启动自动跑时为 true：跑完记一个标记，以后不再自动弹。
  Future<void> _runSelfCheck({bool markFirstRun = false}) async {
    if (_selfCheckRunning) {
      _snack(tr('环境自检正在进行中'));
      return;
    }
    _selfCheckRunning = true;
    final progress = ValueNotifier<SelfCheckProgress>(
      SelfCheckProgress(completed: 0, total: 8, label: tr('准备')),
    );
    final navigator = Navigator.of(context, rootNavigator: true);
    final dialogFuture = showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => SelfCheckProgressCard(progress: progress),
    );
    await WidgetsBinding.instance.endOfFrame;

    setState(() => _stage = tr('自检中…'));
    SelfCheckResult result;
    try {
      result = await SelfCheck.run(
        apiBaseUrl: widget.settings.apiBaseUrl,
        apiKey: widget.settings.apiKey,
        // 本地优先自检：素材 + 布局 + 真渲染一张海报（离线，约 1-2 秒）
        localFirst: true,
        smokeRender: true,
        outputDir: outputDir,
        mode: widget.settings.mode,
        assetsCheck: _checkSymbolAssets,
        layoutCheck: _checkPosterLayout,
        localSmoke: _localPosterSmoke,
        onProgress: (p) => progress.value = p,
      );
    } catch (e) {
      _snack('自检失败：$e');
      if (mounted) navigator.pop();
      await dialogFuture;
      progress.dispose();
      _selfCheckRunning = false;
      if (mounted) setState(() => _stage = '就绪');
      return;
    }
    if (mounted) navigator.pop();
    await dialogFuture;
    progress.dispose();
    _selfCheckRunning = false;
    if (mounted) setState(() => _stage = '就绪');
    if (!mounted) return;

    _appendLog('自检完成：失败 ${result.failCount} 项，警告 ${result.warnCount} 项');
    if (markFirstRun) {
      widget.settings.firstRunSelfCheckDone = true;
      await widget.settings.save();
      _appendLog('首次启动自检已记录，后续可在顶部「自检」按钮手动触发');
    }

    await _showSelfCheckResultDialog(result);
  }

  /// 展示自检 / 线上兼容检查的结果列表。
  Future<void> _showSelfCheckResultDialog(
    SelfCheckResult result, {
    String? title,
  }) {
    return showDialog<void>(
      context: context,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        final String heading = title ??
            (result.allOk
                ? tr('环境正常')
                : tf('发现 {n} 项问题', {'n': result.failCount}));
        return AlertDialog(
          title: Row(
            children: [
              Icon(
                result.allOk ? Icons.check_circle : Icons.error_outline,
                color: result.allOk ? Colors.green : Colors.orange,
                size: 22,
              ),
              const SizedBox(width: 8),
              Expanded(child: Text(heading)),
            ],
          ),
          content: SizedBox(
            width: _dialogW(560),
            height: 420,
            child: ListView(
              children: result.items.map((i) {
                final color = i.ok
                    ? Colors.green
                    : (i.optional ? Colors.orange : Colors.red);
                final icon = i.ok
                    ? Icons.check
                    : (i.optional ? Icons.warning_amber : Icons.close);
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(icon, size: 16, color: color),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              i.name,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 1),
                            Text(
                              i.detail,
                              style: TextStyle(
                                fontSize: 11,
                                color: theme.hintColor,
                              ),
                            ),
                            if (i.fix != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text(
                                  '→ ${i.fix}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: theme.colorScheme.primary,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(tr('知道了')),
            ),
          ],
        );
      },
    );
  }

  /// 「线上兼容环境检查」（⋯ 菜单）：只查线上 spatialillusions 出图所需依赖。
  /// 与本地主路径无关，结果不影响主自检。
  Future<void> _runOnlineCompatCheck() async {
    if (_selfCheckRunning) {
      _snack(tr('环境自检正在进行中'));
      return;
    }
    _selfCheckRunning = true;
    try {
      final SelfCheckResult r = await SelfCheck.runOnlineCompat(
        renderScriptPath: widget.settings.renderScriptPath,
      );
      if (!mounted) return;
      await _showSelfCheckResultDialog(r, title: tr('线上兼容环境检查'));
    } catch (e) {
      _snack('检查失败：$e');
    } finally {
      _selfCheckRunning = false;
    }
  }

  Future<void> _openSettings() async {
    final keyCtrl = TextEditingController(text: widget.settings.apiKey);
    final baseCtrl = TextEditingController(text: widget.settings.apiBaseUrl);
    final scriptCtrl = TextEditingController(
      text: widget.settings.renderScriptPath,
    );
    final modelCtrl = TextEditingController(text: widget.settings.model);
    int modeVal = widget.settings.mode;
    String levelVal = widget.settings.commandLevels == '2' ? '2' : '3';
    String styleVal = widget.settings.uiStyle == 'onyx' ? 'onyx' : 'classic';
    String providerVal =
        widget.settings.providerType == 'openai' ? 'openai' : 'deepseek';
    List<ApiModelInfo> modelOptions = const [];
    bool loadingModels = false;
    String? modelError;
    const modeNames = [
      '识图生成（模式一）',
      '命令行（模式二）',
      'Agent 交接（模式三）',
    ];

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: Text(tr('设置')),
          content: ConstrainedBox(
            // 手机竖屏：内容总高超过屏幕（此前 BOTTOM OVERFLOWED 207px）→
            // 限高 72% + 可滚动；宽度仍用 _dialogW
            constraints: BoxConstraints(
              maxWidth: _dialogW(520),
              maxHeight: MediaQuery.of(context).size.height * 0.72,
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(top: 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<int>(
                    initialValue: modeVal,
                    isExpanded: true, // 手机窄屏：长选项文本右溢 45px → 占满行宽+省略
                    decoration: InputDecoration(
                      labelText: tr('工作模式'),
                      helperText: tr(
                        '模式一：GUI 手动使用｜模式二：CLI 交给 Agent，软件配 API｜模式三：Agent 全权，软件不配 API',
                      ),
                      helperMaxLines: 3,
                      border:
                          _onyxStyle ? InputBorder.none : OutlineInputBorder(),
                    ),
                    items: [
                      for (var i = 0; i < modeNames.length; i++)
                        DropdownMenuItem(
                          value: i,
                          // 安卓端暂不支持模式二（无 CLI）
                          enabled: !(Platform.isAndroid && i == 1),
                          child: Text(
                            (Platform.isAndroid && i == 1)
                                ? '${modeNames[i]}（安卓暂不支持）'
                                : modeNames[i],
                            style: (Platform.isAndroid && i == 1)
                                ? TextStyle(color: Theme.of(ctx).hintColor)
                                : null,
                          ),
                        ),
                    ],
                    onChanged: (v) {
                      if (v == null) return;
                      // 安卓端不允许选模式二
                      if (Platform.isAndroid && v == 1) return;
                      setDlgState(() => modeVal = v);
                    },
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: providerVal,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: tr('服务类型'),
                      helperText: tr(
                        'DeepSeek 使用官方预设；OpenAI 兼容可填任意 /v1 地址（含 OpenCode Go）。',
                      ),
                      helperMaxLines: 3,
                      border: _onyxStyle
                          ? InputBorder.none
                          : const OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'deepseek',
                        child: Text('DeepSeek'),
                      ),
                      DropdownMenuItem(
                        value: 'openai',
                        child: Text('OpenAI 兼容 / OpenCode Go'),
                      ),
                    ],
                    onChanged: (v) {
                      if (v == null) return;
                      setDlgState(() {
                        providerVal = v;
                        modelOptions = const [];
                        modelError = null;
                      });
                    },
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: levelVal,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: tr('指挥层级 commandLevels'),
                      helperText: tr(
                        '默认 3（推荐，排布更紧凑）；2 仅用于特殊宽树，可能反而更宽。会覆盖 JSON 根节点的设置。',
                      ),
                      helperMaxLines: 3,
                      border: _onyxStyle
                          ? InputBorder.none
                          : const OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: '3',
                        child: Text('3 · 默认（推荐）'),
                      ),
                      DropdownMenuItem(
                        value: '2',
                        child: Text('2 · 特殊宽树'),
                      ),
                    ],
                    onChanged: (v) {
                      if (v == null) return;
                      setDlgState(() => levelVal = v);
                    },
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: styleVal,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: tr('界面风格'),
                      helperText: tr(
                        '经典 = 现有界面；Onyx = 纯黑高对比实验风格，保留全部功能',
                      ),
                      helperMaxLines: 3,
                      border: _onyxStyle
                          ? InputBorder.none
                          : const OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'classic',
                        child: Text('经典'),
                      ),
                      DropdownMenuItem(
                        value: 'onyx',
                        child: Text('Onyx Chapters（实验）'),
                      ),
                    ],
                    onChanged: (v) {
                      if (v == null) return;
                      setDlgState(() => styleVal = v);
                    },
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(ctx).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const OnyxPreviewPage(),
                          ),
                        );
                      },
                      icon: const Icon(Icons.visibility_outlined, size: 16),
                      label: Text(tr('预览 Onyx 风格')),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: keyCtrl,
                    obscureText: true,
                    // 模式三不调用本软件 API，但允许预先配置，切到模式一/二后生效
                    enabled: true,
                    decoration: InputDecoration(
                      labelText: 'API Key（OpenAI / DeepSeek）',
                      hintText: 'sk-...',
                      helperText: tr(
                        modeVal == 2
                            ? '模式三不调用本软件 API；可预先配置，切到模式一/二后生效'
                            : '仅存于本机配置文件（DPAPI / 混淆存储）',
                      ),
                      helperMaxLines: 3,
                      border: _onyxStyle
                          ? InputBorder.none
                          : const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: baseCtrl,
                    enabled: true,
                    keyboardType: TextInputType.url,
                    decoration: InputDecoration(
                      labelText: providerVal == 'deepseek'
                          ? tr('API 地址（DeepSeek）')
                          : tr('API 地址（OpenAI 兼容）'),
                      hintText:
                          'https://api.deepseek.com 或 https://api.openai.com/v1',
                      helperText: tr(
                        '填到 /v1 为止；也接受完整 /chat/completions。DeepSeek 留默认即可。',
                      ),
                      helperMaxLines: 3,
                      border: _onyxStyle
                          ? InputBorder.none
                          : const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      ActionChip(
                        label: const Text('DeepSeek'),
                        onPressed: () => setDlgState(
                          () => baseCtrl.text = 'https://api.deepseek.com',
                        ),
                      ),
                      ActionChip(
                        label: const Text('OpenAI'),
                        onPressed: () => setDlgState(
                          () => baseCtrl.text = 'https://api.openai.com/v1',
                        ),
                      ),
                      ActionChip(
                        label: const Text('OpenCode Go'),
                        onPressed: () => setDlgState(() {
                          baseCtrl.text = 'https://opencode.ai/zen/go/v1';
                          providerVal = 'openai';
                          modelOptions = const [];
                          modelError = null;
                        }),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (providerVal == 'deepseek') ...[
                    DropdownButtonFormField<String>(
                      initialValue:
                          SettingsStore.knownModels.containsKey(modelCtrl.text)
                              ? modelCtrl.text
                              : null,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: tr('识图模型'),
                        helperText: tr(
                          modeVal == 2
                              ? '模式三不调用本软件模型；可预先配置'
                              : '需与 API 地址匹配；可手填自定义模型 id',
                        ),
                        helperMaxLines: 3,
                        border: _onyxStyle
                            ? InputBorder.none
                            : const OutlineInputBorder(),
                      ),
                      items: [
                        ...SettingsStore.knownModels.entries.map(
                          (e) => DropdownMenuItem(
                            value: e.key,
                            child: Text(e.value),
                          ),
                        ),
                        DropdownMenuItem(
                          value: '__custom__',
                          child: Text(tr('自定义…')),
                        ),
                      ],
                      onChanged: (v) {
                        if (v == null) return;
                        if (v == '__custom__') {
                          modelCtrl.clear();
                        } else {
                          modelCtrl.text = v;
                        }
                        setDlgState(() {});
                      },
                    ),
                    const SizedBox(height: 8),
                  ],
                  if (providerVal == 'openai') ...[
                    OutlinedButton.icon(
                      onPressed: loadingModels
                          ? null
                          : () async {
                              final base = baseCtrl.text.trim();
                              final key = keyCtrl.text.trim();
                              if (base.isEmpty || key.isEmpty) {
                                setDlgState(
                                  () => modelError = '请先填写 API 地址和 API Key',
                                );
                                return;
                              }
                              setDlgState(() {
                                loadingModels = true;
                                modelError = null;
                              });
                              final result = await fetchApiModels(
                                apiBaseUrl: base,
                                apiKey: key,
                              );
                              if (!ctx.mounted) return;
                              setDlgState(() {
                                loadingModels = false;
                                modelOptions = result.models;
                                modelError = result.error ?? result.warning;
                                if (result.models.isNotEmpty) {
                                  final ids =
                                      result.models.map((m) => m.id).toSet();
                                  if (!ids.contains(modelCtrl.text)) {
                                    final vision = result.models
                                        .where((m) => m.vision)
                                        .toList();
                                    modelCtrl.text =
                                        (_inputMode == InputMode.material &&
                                                vision.isNotEmpty)
                                            ? vision.first.id
                                            : result.models.first.id;
                                  }
                                }
                              });
                            },
                      icon: loadingModels
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.download_outlined, size: 16),
                      label: Text(loadingModels ? tr('读取中…') : tr('读取模型列表')),
                    ),
                    if (loadingModels) ...[
                      const SizedBox(height: 4),
                      const LinearProgressIndicator(minHeight: 2),
                    ],
                    if (modelError != null) ...[
                      const SizedBox(height: 4),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          modelError!,
                          style: TextStyle(
                            fontSize: 12,
                            color: Theme.of(ctx).colorScheme.error,
                          ),
                        ),
                      ),
                    ],
                    if (modelOptions.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        key: ValueKey(
                          'api-models-${modelOptions.length}-${modelCtrl.text}',
                        ),
                        initialValue:
                            modelOptions.any((m) => m.id == modelCtrl.text)
                                ? modelCtrl.text
                                : null,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: tr('可用模型'),
                          helperText:
                              tr('来自 API 的 /models；标注 vision 的模型支持图片输入'),
                          helperMaxLines: 2,
                          border: _onyxStyle
                              ? InputBorder.none
                              : const OutlineInputBorder(),
                        ),
                        items: [
                          for (final m in modelOptions)
                            DropdownMenuItem(
                              value: m.id,
                              child: Text(
                                m.displayName,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (v) {
                          if (v == null) return;
                          setDlgState(() => modelCtrl.text = v);
                        },
                      ),
                    ],
                    const SizedBox(height: 8),
                  ],
                  TextField(
                    controller: modelCtrl,
                    enabled: true,
                    decoration: InputDecoration(
                      labelText: providerVal == 'deepseek'
                          ? tr('模型 id（可手填）')
                          : tr('模型 id（可手填，列表失败时用）'),
                      hintText: providerVal == 'deepseek'
                          ? 'deepseek-flash'
                          : '例如 deepseek-v4.1-flash',
                      helperText: modeVal == 2 ? tr('模式三不调用本软件模型；可预先配置') : null,
                      border: _onyxStyle
                          ? InputBorder.none
                          : const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: widget.settings.language.isEmpty
                        ? 'auto'
                        : widget.settings.language,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: '界面语言 / Language',
                      border:
                          _onyxStyle ? InputBorder.none : OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'auto',
                        child: Text('跟随系统 / System'),
                      ),
                      DropdownMenuItem(value: 'zh', child: Text('中文')),
                      DropdownMenuItem(value: 'en', child: Text('English')),
                    ],
                    onChanged: (v) async {
                      widget.settings.language =
                          (v == null || v == 'auto') ? '' : v;
                      applyLanguage(widget.settings.language);
                      await widget.settings.save();
                      setDlgState(() {});
                    },
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () => showTutorialDialog(ctx),
                        icon: const Icon(Icons.menu_book_outlined, size: 16),
                        label: Text(tr('查看内置教程（纯文字）')),
                      ),
                      OutlinedButton.icon(
                        onPressed: () async {
                          Navigator.of(ctx).pop();
                          await Future<void>.delayed(
                              const Duration(milliseconds: 200));
                          if (mounted) await _showOnboarding(replay: true);
                        },
                        icon: const Icon(Icons.school_outlined, size: 16),
                        label: Text(tr('重新查看使用引导')),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  // 渲染脚本与 node 说明仅桌面有意义；安卓走 WebView 渲染，隐藏以省高度
                  if (!Platform.isAndroid) ...[
                    TextField(
                      controller: scriptCtrl,
                      decoration: InputDecoration(
                        labelText: tr('线上兼容渲染脚本 render_orbat.js'),
                        helperText: tr('仅「兼容出图（线上）」使用；默认本地出图不需要'),
                        helperMaxLines: 2,
                        border: _onyxStyle
                            ? InputBorder.none
                            : OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      tr(
                        '说明：默认「出图」是本地海报风（离线，不需要 node/浏览器/网络）。\n'
                        '这里配置的 render_orbat.js 仅用于 ⋯ 菜单里的「兼容出图（线上）」，需要 node ≥ 24 与 Chrome/Edge。',
                      ),
                      style: TextStyle(fontSize: 12),
                    ),
                    const Divider(height: 24),
                  ],
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      tr('日志与诊断'),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: SelectableText(
                      AppLogger.instance.logDirPath ?? '（日志未启用：目录不可写）',
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _openLogDir,
                        icon: const Icon(Icons.folder_open, size: 16),
                        label: Text(tr('打开日志目录')),
                      ),
                      OutlinedButton.icon(
                        onPressed: _exportLog,
                        icon: const Icon(Icons.save_alt, size: 16),
                        label: Text(tr('导出本次日志')),
                      ),
                      OutlinedButton.icon(
                        onPressed: _copyDiagnostics,
                        icon: const Icon(Icons.copy_all, size: 16),
                        label: Text(tr('复制诊断信息')),
                      ),
                    ],
                  ),
                  const Divider(height: 24),
                  Align(
                    alignment: Alignment.center,
                    child: Text(
                      '${tr('软件版本')} v$kAppVersion',
                      style: TextStyle(
                        fontSize: 11,
                        color: Theme.of(ctx).hintColor,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(tr('取消')),
            ),
            FilledButton(
              onPressed: () async {
                widget.settings.apiKey = keyCtrl.text.trim();
                final base = baseCtrl.text.trim();
                widget.settings.apiBaseUrl =
                    base.isEmpty ? SettingsStore.defaultApiBaseUrl : base;
                widget.settings.providerType = providerVal;
                widget.settings.renderScriptPath = scriptCtrl.text.trim();
                final model = modelCtrl.text.trim();
                if (providerVal == 'openai' && model.isEmpty) {
                  setDlgState(
                    () => modelError = '请先读取模型列表或手填模型 id',
                  );
                  return;
                }
                widget.settings.model = model.isEmpty
                    ? (providerVal == 'deepseek'
                        ? SettingsStore.defaultDeepSeekModel
                        : '')
                    : model;
                widget.settings.mode = modeVal;
                widget.settings.commandLevels = levelVal;
                final previousStyle = widget.settings.uiStyle;
                widget.settings.uiStyle = styleVal;
                if (styleVal == 'onyx' && previousStyle != 'onyx') {
                  _mobilePane = 3;
                } else if (styleVal != 'onyx' && previousStyle == 'onyx') {
                  _mobilePane = 0;
                }
                await widget.settings.save();
                if (ctx.mounted) Navigator.pop(ctx);
                if (previousStyle != styleVal) {
                  Future<void>.delayed(
                    const Duration(milliseconds: 500),
                    () {
                      if (mounted) widget.onUiStyleChanged();
                    },
                  );
                }
                _appendLog('设置已保存');
              },
              child: Text(tr('保存')),
            ),
          ],
        ),
      ),
    );
    keyCtrl.dispose();
    baseCtrl.dispose();
    scriptCtrl.dispose();
  }

  // ---------------------------------------------------------------- UI

  bool get _onyxStyle => widget.settings.uiStyle == 'onyx';

  Widget _onyxRail(int parts, double progress) {
    final onyx = context.onyx;
    final int reached = (progress.clamp(0.0, 1.0) * parts).ceil();
    return Row(
      children: <Widget>[
        for (var i = 0; i < parts; i++) ...<Widget>[
          if (i > 0) const SizedBox(width: OnyxSizes.railGap),
          Expanded(
            child: Container(
              height: OnyxSizes.railHeight,
              decoration: BoxDecoration(
                color: i < reached ? onyx.ink : onyx.lift,
                borderRadius: BorderRadius.circular(OnyxSizes.railHeight),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _onyxKey({
    required IconData icon,
    required String label,
    VoidCallback? onTap,
  }) {
    final onyx = context.onyx;
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(OnyxRadii.key),
        child: Column(
          children: <Widget>[
            Container(
              width: OnyxSizes.squareKey,
              height: OnyxSizes.squareKey,
              decoration: BoxDecoration(
                color: onyx.key,
                borderRadius: BorderRadius.circular(OnyxRadii.key),
              ),
              child: Icon(icon, size: 17, color: onyx.ink),
            ),
            const SizedBox(height: OnyxSpace.x6),
            Text(
              label,
              style: onyxText(
                size: 10.5,
                weight: FontWeight.w600,
                color: onyx.ink3,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Onyx 移动端概览页：真实数据 + 现有动作，不改动任何业务流程。
  Widget _buildOnyxOverview() {
    final tree = _tree;
    final report = _report;
    final int nodes = tree?.count ?? 0;
    final int red = report?.redCount ?? 0;
    final int warn = report?.warnCount ?? 0;
    final double progress = _rendering
        ? _renderProgress.clamp(0.0, 1.0)
        : (report == null ? 0.0 : (report.ok ? 1.0 : 0.5));
    final String stage = _rendering ? _renderStageName : _stage;
    final onyx = context.onyx;

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        OnyxSpace.textMargin,
        OnyxSpace.x8,
        OnyxSpace.textMargin,
        OnyxSpace.x24,
      ),
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    tr('概览'),
                    style: onyxText(
                      size: 32,
                      weight: FontWeight.w800,
                      color: onyx.ink,
                      height: 1.15,
                    ),
                  ),
                ],
              ),
            ),
            InkWell(
              onTap: _openSettings,
              borderRadius: BorderRadius.circular(OnyxRadii.full),
              child: Container(
                width: OnyxSizes.discSmall,
                height: OnyxSizes.discSmall,
                decoration: BoxDecoration(
                  color: onyx.key,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.settings_outlined,
                  size: 17,
                  color: onyx.ink,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: OnyxSpace.x20),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: <Widget>[
            Text(
              '$nodes',
              style: onyxText(
                size: 64,
                weight: FontWeight.w800,
                color: onyx.ink,
                height: 1.0,
              ),
            ),
            const SizedBox(width: OnyxSpace.x6),
            Text(
              tr('节点'),
              style: onyxText(
                size: 24,
                weight: FontWeight.w800,
                color: onyx.ink2,
              ),
            ),
            const Spacer(),
            Text(
              '${tr('红牌')} $red',
              style: onyxText(
                size: 13,
                weight: FontWeight.w600,
                color: red > 0 ? onyx.validationRed : onyx.ink3,
              ),
            ),
          ],
        ),
        const SizedBox(height: OnyxSpace.x16),
        _onyxRail(5, progress),
        const SizedBox(height: OnyxSpace.x8),
        Row(
          children: <Widget>[
            Text(
              _rendering ? '${(progress * 100).round()}%' : stage,
              style: onyxText(
                size: 11.5,
                weight: FontWeight.w600,
                color: onyx.ink3,
              ),
            ),
            const Spacer(),
            Text(
              '${tr('警告')} $warn',
              style: onyxText(
                size: 11.5,
                weight: FontWeight.w600,
                color: warn > 0 ? onyx.validationAmber : onyx.ink3,
              ),
            ),
          ],
        ),
        const SizedBox(height: OnyxSpace.x24),
        Row(
          children: <Widget>[
            _onyxKey(
              icon: Icons.image_outlined,
              label: tr('选择图片'),
              onTap: _busy ? null : _pickImage,
            ),
            const SizedBox(width: OnyxSpace.x8),
            _onyxKey(
              icon: Icons.auto_awesome_outlined,
              label: tr('生成'),
              onTap: _busy ? null : _generate,
            ),
            const SizedBox(width: OnyxSpace.x8),
            _onyxKey(
              icon: Icons.photo_outlined,
              label: tr('出图'),
              onTap: _busy ? null : _render,
            ),
            const SizedBox(width: OnyxSpace.x8),
            _onyxKey(
              icon: Icons.folder_open_outlined,
              label: tr('打开 JSON'),
              onTap: _busy ? null : _openJson,
            ),
          ],
        ),
        const SizedBox(height: OnyxSpace.x24),
        if (report == null)
          Container(
            padding: const EdgeInsets.all(OnyxSpace.x16),
            decoration: BoxDecoration(
              color: onyx.sheet,
              borderRadius: BorderRadius.circular(OnyxRadii.tile),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  tr('还没有编制数据'),
                  style: onyxText(
                    size: 16,
                    weight: FontWeight.w700,
                    color: onyx.ink,
                  ),
                ),
                const SizedBox(height: OnyxSpace.x6),
                Text(
                  tr('选择编制图或打开已有 JSON 开始。'),
                  style: onyxText(
                    size: 12,
                    weight: FontWeight.w500,
                    color: onyx.ink3,
                  ),
                ),
              ],
            ),
          ),
        if (report != null)
          Container(
            padding: const EdgeInsets.all(OnyxSpace.x14),
            decoration: BoxDecoration(
              color: onyx.sheet,
              borderRadius: BorderRadius.circular(OnyxRadii.tile),
            ),
            child: Row(
              children: <Widget>[
                Icon(
                  report.ok ? Icons.check_circle : Icons.error_outline,
                  size: 18,
                  color: report.ok ? onyx.validationGreen : onyx.validationRed,
                ),
                const SizedBox(width: OnyxSpace.x10),
                Expanded(
                  child: Text(
                    report.ok
                        ? '${tr('校验通过')} · $nodes ${tr('节点')}'
                        : '${tr('红牌')} $red · ${tr('警告')} $warn',
                    style: onyxText(
                      size: 13,
                      weight: FontWeight.w600,
                      color: onyx.ink2,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => setState(() => _mobilePane = 1),
                  child: Text(tr('查看')),
                ),
              ],
            ),
          ),
        if (_pngPath != null || _svgPath != null) ...<Widget>[
          const SizedBox(height: OnyxSpace.x12),
          Container(
            padding: const EdgeInsets.all(OnyxSpace.x14),
            decoration: BoxDecoration(
              color: onyx.sheet,
              borderRadius: BorderRadius.circular(OnyxRadii.tile),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  tr('最近出图'),
                  style: onyxText(
                    size: 10.5,
                    weight: FontWeight.w700,
                    color: onyx.ink3,
                    letterSpacing: 0.7,
                  ),
                ),
                const SizedBox(height: OnyxSpace.x6),
                SelectableText(
                  _pngPath ?? _svgPath!,
                  style: onyxText(
                    size: 11.5,
                    weight: FontWeight.w500,
                    color: onyx.ink2,
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: OnyxSpace.x24),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // 窄屏（手机竖屏）：三面板并排放不下，改「分段切换」+ AppBar 收纳
    final narrow = MediaQuery.of(context).size.width < 640;
    final Widget content = Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            const Icon(Icons.account_tree_outlined, size: 22),
            if (!narrow) ...[
              const SizedBox(width: 10),
              Text(tr('编制图生成器'), style: TextStyle(fontSize: 18)),
            ],
            const SizedBox(width: 12),
            if (_busy)
              const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
          ],
        ),
        actions: narrow ? _buildMobileActions(theme) : _buildDesktopActions(),
      ),
      body: narrow
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: IndexedStack(
                    index: _mobilePane,
                    children: [
                      _buildInputPane(theme),
                      _buildTreePane(theme),
                      _buildPreviewPane(theme),
                      if (_onyxStyle) _buildOnyxOverview(),
                    ],
                  ),
                ),
                _buildPorcelainTabBar(theme),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildStepBar(theme),
                Expanded(
                  child: IndexedStack(
                    index: _step,
                    children: [
                      Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 1040),
                          child: _buildInputPane(theme),
                        ),
                      ),
                      _buildTreePane(theme),
                      Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 1500),
                          child: _buildPreviewPane(theme),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
      bottomNavigationBar: _buildStatusBar(theme),
    );

    if (!Platform.isAndroid || _androidRenderController == null) return content;
    // WebView 必须在树上才能执行 JS；放在最底层，被不透明的 Scaffold 完全遮住。
    return Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: WebViewWidget(controller: _androidRenderController!),
          ),
        ),
        content,
      ],
    );
  }

  /// 桌面端 AppBar 动作：主操作 + 自检/设置 + 「⋯」菜单（Porcelain 减法）
  List<Widget> _buildDesktopActions() => [
        OutlinedButton.icon(
          onPressed: _busy ? null : _pickImage,
          icon: const Icon(Icons.image_outlined, size: 18),
          label: Text(tr('选择图片')),
        ),
        const SizedBox(width: 6),
        OutlinedButton.icon(
          onPressed: _busy ? null : _openJson,
          icon: const Icon(Icons.file_open_outlined, size: 18),
          label: Text(tr('打开编制 JSON')),
        ),
        const SizedBox(width: 6),
        _tree == null
            ? FilledButton.icon(
                onPressed: _busy ? null : _generate,
                icon: const Icon(Icons.auto_awesome, size: 18),
                label: Text(tr('生成编制')),
              )
            : OutlinedButton.icon(
                onPressed: _busy ? null : _generate,
                icon: const Icon(Icons.auto_awesome, size: 18),
                label: Text(tr('重新生成')),
              ),
        const SizedBox(width: 6),
        // 出图主路径：本地海报风（编辑器同一套布局与军标），离线可用。
        // 线上 spatialillusions 降级为兼容模式，收进 ⋯ 菜单，默认不跑。
        _tree == null
            ? OutlinedButton.icon(
                onPressed: null,
                icon: const Icon(Icons.photo_outlined, size: 18),
                label: Text(tr('出图')),
              )
            : Tooltip(
                message: tr('本地出图（海报风）：白底 PNG，含标题/梯队/图例/页脚；离线可用'),
                child: FilledButton.icon(
                  onPressed: _busy ? null : _renderPoster,
                  icon: const Icon(Icons.photo_outlined, size: 18),
                  label: Text(tr('出图')),
                ),
              ),
        const SizedBox(width: 10),
        IconButton(
          tooltip: tr('环境自检（检查依赖与工具是否齐全）'),
          onPressed: _busy ? null : _runSelfCheck,
          icon: const Icon(Icons.health_and_safety_outlined),
        ),
        IconButton(
          tooltip: tr('设置'),
          onPressed: _openSettings,
          icon: const Icon(Icons.settings_outlined),
        ),
        PopupMenuButton<String>(
          tooltip: tr('更多功能'),
          onSelected: (v) {
            switch (v) {
              case 'json':
                _openJson();
                break;
              case 'usage':
                _showUsage();
                break;
              case 'conv':
                _showConversation();
                break;
              case 'tutorial':
                showTutorialDialog(context);
                break;
              case 'reset':
                _resetApp();
                break;
              case 'theme':
                widget.onToggleTheme();
                break;
              case 'online':
                _render();
                break;
              case 'onlinecheck':
                _runOnlineCompatCheck();
                break;
            }
          },
          itemBuilder: (_) => [
            _menuItem('json', Icons.folder_open_outlined, tr('打开编制 JSON')),
            _menuItem('online', Icons.cloud_outlined, tr('兼容出图（线上）')),
            _menuItem('onlinecheck', Icons.fact_check_outlined,
                tr('线上兼容环境检查')),
            _menuItem('usage', Icons.data_usage_outlined, tr('API 用量')),
            _menuItem('conv', Icons.chat_bubble_outline, tr('API 对话')),
            _menuItem('tutorial', Icons.menu_book_outlined, tr('教程')),
            _menuItem('theme', Icons.brightness_6_outlined, tr('切换外观（黑/白）')),
            _menuItem('reset', Icons.refresh, tr('重置')),
          ],
        ),
        const SizedBox(width: 8),
      ];

  PopupMenuItem<String> _menuItem(String value, IconData icon, String label) {
    return PopupMenuItem<String>(
      value: value,
      child: ListTile(
        leading: Icon(icon, size: 20),
        title: Text(label, style: const TextStyle(fontSize: 14)),
        contentPadding: EdgeInsets.zero,
        dense: true,
      ),
    );
  }

  /// 窄屏（手机）AppBar 动作：核心操作保留，其余收进「更多」菜单
  List<Widget> _buildMobileActions(ThemeData theme) => [
        FilledButton.icon(
          onPressed: _busy ? null : _generate,
          icon: const Icon(Icons.auto_awesome, size: 16),
          label: Text(tr('生成')),
        ),
        OutlinedButton.icon(
          onPressed: (_busy || _tree == null) ? null : _renderPoster,
          icon: const Icon(Icons.photo_outlined, size: 16),
          label: Text(tr('出图')),
        ),
        PopupMenuButton<String>(
          tooltip: tr('更多功能'),
          onSelected: (v) {
            switch (v) {
              case 'plugin':
                _runPluginBridge();
                break;
              case 'prompts':
                _exportAgentPrompts();
                break;
              case 'image':
                _pickImage();
                break;
              case 'json':
                _openJson();
                break;
              case 'usage':
                _showUsage();
                break;
              case 'conv':
                _showConversation();
                break;
              case 'tutorial':
                showTutorialDialog(context);
                break;
              case 'check':
                _runSelfCheck();
                break;
              case 'theme':
                widget.onToggleTheme();
                break;
              case 'online':
                _render();
                break;
              case 'onlinecheck':
                _runOnlineCompatCheck();
                break;
              case 'settings':
                _openSettings();
                break;
              case 'reset':
                _resetApp();
                break;
            }
          },
          itemBuilder: (_) => [
            PopupMenuItem(
              value: 'plugin',
              child: ListTile(
                leading: Icon(Icons.extension_outlined, size: 20),
                title:
                    Text(tr('插件处理 · Agent 交接'), style: TextStyle(fontSize: 14)),
                contentPadding: EdgeInsets.zero,
                dense: true,
              ),
            ),
            PopupMenuItem(
              value: 'prompts',
              child: ListTile(
                leading: Icon(Icons.description_outlined, size: 20),
                title: Text(tr('导出 Agent 提示词'), style: TextStyle(fontSize: 14)),
                contentPadding: EdgeInsets.zero,
                dense: true,
              ),
            ),
            PopupMenuItem(
              value: 'image',
              child: ListTile(
                leading: Icon(Icons.image_outlined, size: 20),
                title: Text(tr('选择图片'), style: TextStyle(fontSize: 14)),
                contentPadding: EdgeInsets.zero,
                dense: true,
              ),
            ),
            PopupMenuItem(
              value: 'json',
              child: ListTile(
                leading: Icon(Icons.folder_open_outlined, size: 20),
                title: Text(tr('打开编制 JSON'), style: TextStyle(fontSize: 14)),
                contentPadding: EdgeInsets.zero,
                dense: true,
              ),
            ),
            PopupMenuItem(
              value: 'online',
              child: ListTile(
                leading: Icon(Icons.cloud_outlined, size: 20),
                title:
                    Text(tr('兼容出图（线上）'), style: TextStyle(fontSize: 14)),
                contentPadding: EdgeInsets.zero,
                dense: true,
              ),
            ),
            PopupMenuItem(
              value: 'onlinecheck',
              child: ListTile(
                leading: Icon(Icons.fact_check_outlined, size: 20),
                title: Text(tr('线上兼容环境检查'),
                    style: TextStyle(fontSize: 14)),
                contentPadding: EdgeInsets.zero,
                dense: true,
              ),
            ),
            PopupMenuItem(
              value: 'usage',
              child: ListTile(
                leading: Icon(Icons.data_usage_outlined, size: 20),
                title: Text(tr('API 用量'), style: TextStyle(fontSize: 14)),
                contentPadding: EdgeInsets.zero,
                dense: true,
              ),
            ),
            PopupMenuItem(
              value: 'conv',
              child: ListTile(
                leading: Icon(Icons.chat_bubble_outline, size: 20),
                title: Text(tr('API 对话'), style: TextStyle(fontSize: 14)),
                contentPadding: EdgeInsets.zero,
                dense: true,
              ),
            ),
            PopupMenuItem(
              value: 'tutorial',
              child: ListTile(
                leading: Icon(Icons.menu_book_outlined, size: 20),
                title: Text(tr('教程'), style: TextStyle(fontSize: 14)),
                contentPadding: EdgeInsets.zero,
                dense: true,
              ),
            ),
            PopupMenuItem(
              value: 'check',
              child: ListTile(
                leading: Icon(Icons.health_and_safety_outlined, size: 20),
                title: Text(tr('环境自检'), style: TextStyle(fontSize: 14)),
                contentPadding: EdgeInsets.zero,
                dense: true,
              ),
            ),
            PopupMenuItem(
              value: 'theme',
              child: ListTile(
                leading: Icon(Icons.brightness_6_outlined, size: 20),
                title: Text(tr('切换外观（黑/白）'), style: TextStyle(fontSize: 14)),
                contentPadding: EdgeInsets.zero,
                dense: true,
              ),
            ),
            PopupMenuItem(
              value: 'settings',
              child: ListTile(
                leading: Icon(Icons.settings_outlined, size: 20),
                title: Text(tr('设置'), style: TextStyle(fontSize: 14)),
                contentPadding: EdgeInsets.zero,
                dense: true,
              ),
            ),
            PopupMenuItem(
              value: 'reset',
              child: ListTile(
                leading: Icon(Icons.refresh, size: 20),
                title: Text(tr('重置'), style: TextStyle(fontSize: 14)),
                contentPadding: EdgeInsets.zero,
                dense: true,
              ),
            ),
          ],
        ),
        const SizedBox(width: 4),
      ];

  /// Porcelain Deck floating tab capsule (mobile).
  Widget _buildPorcelainTabBar(ThemeData theme) {
    final c = context.onyx;
    final items = <(int, IconData, String)>[
      (0, Icons.edit_note_outlined, tr('资料')),
      (1, Icons.account_tree_outlined, tr('编制')),
      (2, Icons.image_outlined, tr('预览')),
      if (_onyxStyle) (3, Icons.dashboard_outlined, tr('概览')),
    ];
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 6, 20, 12),
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: c.sheet,
        borderRadius: BorderRadius.circular(OnyxRadii.full),
        border: Border.all(color: c.hairline, width: 0.5),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        children: items.map((it) {
          final bool selected = _mobilePane == it.$1;
          return Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(OnyxRadii.full),
              onTap: () => setState(() => _mobilePane = it.$1),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                height: 50,
                decoration: BoxDecoration(
                  color: selected ? c.key : Colors.transparent,
                  borderRadius: BorderRadius.circular(OnyxRadii.full),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    Icon(it.$2, size: 18, color: selected ? c.ink : c.ink3),
                    const SizedBox(height: 2),
                    Text(
                      it.$3,
                      style: onyxText(
                        size: 11.5,
                        weight: FontWeight.w700,
                        color: selected ? c.ink : c.ink3,
                        height: 1.0,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildInputPane(ThemeData theme) {
    return Padding(
      padding: _onyxStyle
          ? const EdgeInsets.fromLTRB(20, 16, 20, 24)
          : const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentedButton<InputMode>(
            segments: [
              ButtonSegment(
                value: InputMode.material,
                icon: Icon(Icons.perm_media_outlined, size: 16),
                label: Text(tr('资料为主')),
              ),
              ButtonSegment(
                value: InputMode.textOnly,
                icon: Icon(Icons.text_fields, size: 16),
                label: Text(tr('纯文本')),
              ),
            ],
            selected: {_inputMode},
            showSelectedIcon: false,
            style: const ButtonStyle(
              visualDensity: VisualDensity.compact,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onSelectionChanged:
                _busy ? null : (v) => setState(() => _inputMode = v.first),
          ),
          const SizedBox(height: 10),
          if (_inputMode == InputMode.material) ...[
            // 图片区
            InkWell(
              onTap: _busy ? null : _pickImage,
              borderRadius: BorderRadius.circular(10),
              child: Container(
                height: 180,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: theme.dividerColor),
                  color: theme.colorScheme.surfaceContainerHighest.withValues(
                    alpha: 0.3,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: _image == null
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.add_photo_alternate_outlined,
                              size: 34,
                              color: theme.hintColor,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              tr('点击选择编制图'),
                              style: TextStyle(color: theme.hintColor),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'PNG / JPG',
                              style: TextStyle(
                                fontSize: 11,
                                color: theme.hintColor,
                              ),
                            ),
                          ],
                        ),
                      )
                    : Image.file(_image!, fit: BoxFit.contain),
              ),
            ),
            if (_image != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _image!.path.split(RegExp(r'[\\/]')).last,
                        style: theme.textTheme.bodySmall,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    IconButton(
                      tooltip: tr('移除'),
                      visualDensity: VisualDensity.compact,
                      onPressed:
                          _busy ? null : () => setState(() => _image = null),
                      icon: const Icon(Icons.close, size: 16),
                    ),
                  ],
                ),
              ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Text(
                _inputMode == InputMode.material
                    ? tr('补充说明（可选）')
                    : tr('编制资料（纯文本）'),
                style: theme.textTheme.bodySmall,
              ),
              if (_inputMode == InputMode.textOnly) ...[
                const SizedBox(width: 6),
                Text(
                  tr('（直接粘贴或手打单位清单）'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.hintColor,
                    fontSize: 11,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          Expanded(
            flex: _inputMode == InputMode.material ? 1 : 3,
            child: TextField(
              controller: _textCtrl,
              maxLines: null,
              expands: true,
              textAlignVertical: TextAlignVertical.top,
              decoration: InputDecoration(
                hintText: _inputMode == InputMode.material
                    ? tr(
                        '可补充：编制年代、番号体系、需要保留的原文缩写等。\n'
                        '大图也可以给结构提示：\n'
                        '总根：第1近卫机械化师\n'
                        '下辖：师部、第453机械化旅、第51机械化旅',
                      )
                    : tr(
                        '粘贴文字资料，例如：\n'
                        '第1步兵团（空中机动战斗团）\n'
                        '- 指挥与勤务连\n'
                        '  - 情报科\n'
                        '  - 通信排\n'
                        '- 轻型侦察连\n'
                        '……\n\n'
                        '每行一个单位，用缩进表示层级即可。',
                      ),
                border:
                    _onyxStyle ? InputBorder.none : const OutlineInputBorder(),
                contentPadding: const EdgeInsets.all(10),
              ),
              style: const TextStyle(fontSize: 13),
            ),
          ),
          if (_inputMode == InputMode.material) ...[
            const SizedBox(height: 10),
            Text(
              tr('提示：模型偏好中文单位名；外文资料可在补充说明里要求保留原始缩写。'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.hintColor,
              ),
            ),
          ],
          const SizedBox(height: 6),
          // 全中文输出开关（默认勾选）：决定 JSON 里是中文译名还是原文称号
          Tooltip(
            message: tr(
              widget.settings.forceChinese
                  ? '勾选：名称与注释输出中文（外文单位译名）'
                  : '未勾选：名称保留原文称号/番号，注释保留原文，便于与原图对照',
            ),
            child: InkWell(
              onTap: _busy ? null : _toggleForceChinese,
              borderRadius: BorderRadius.circular(6),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    SizedBox(
                      width: 22,
                      height: 22,
                      child: Checkbox(
                        value: widget.settings.forceChinese,
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        onChanged: _busy ? null : (_) => _toggleForceChinese(),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        tr('全中文输出（名称与注释译成中文）'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 「资料摘要」：只读展示本次生成用的资料图片与补充说明。
  Future<void> _showMaterialSummary() async {
    final String note = _textCtrl.text.trim();
    final Size screen = MediaQuery.of(context).size;
    await showDialog<void>(
      context: context,
      builder: (BuildContext c) {
        final c2 = c.onyx;
        return AlertDialog(
          title: Row(
            children: <Widget>[
              const Icon(Icons.receipt_long_outlined, size: 18),
              const SizedBox(width: 8),
              Text(tr('资料摘要')),
            ],
          ),
          content: SizedBox(
            width: math.min(620, screen.width * 0.8),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    _inputMode == InputMode.material ? tr('资料图片') : tr('纯文本模式'),
                    style: onyxText(
                        size: 11.5, weight: FontWeight.w600, color: c2.ink2),
                  ),
                  const SizedBox(height: 6),
                  if (_image != null)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 240),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: Image.file(_image!, fit: BoxFit.contain),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _image!.path,
                          style: onyxText(size: 10, color: c2.ink3),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    )
                  else
                    Text(
                      tr('（未选择资料图片）'),
                      style: onyxText(size: 11.5, color: c2.ink3),
                    ),
                  const SizedBox(height: 14),
                  Text(
                    tr('补充说明'),
                    style: onyxText(
                        size: 11.5, weight: FontWeight.w600, color: c2.ink2),
                  ),
                  const SizedBox(height: 6),
                  SelectableText(
                    note.isEmpty ? tr('（空）') : note,
                    style: onyxText(size: 12.5, color: c2.ink),
                  ),
                ],
              ),
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(c).pop(),
              child: Text(tr('关闭')),
            ),
          ],
        );
      },
    );
  }

  /// 桌面端三步递进条：资料输入 → 编辑 → 出图。
  Widget _buildStepBar(ThemeData theme) {
    final c = context.onyx;

    Widget step(int i, String label, IconData icon) {
      final bool active = _step == i;
      final bool done = _step > i;
      return InkWell(
        borderRadius: BorderRadius.circular(OnyxRadii.full),
        onTap: () => setState(() => _step = i),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 20,
                height: 20,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: active
                      ? c.accent
                      : (done ? c.accent.withValues(alpha: 0.18) : c.key),
                ),
                child: done
                    ? Icon(Icons.check, size: 13, color: c.accent)
                    : Text(
                        '${i + 1}',
                        style: onyxText(
                          size: 11,
                          weight: FontWeight.w700,
                          color: active ? Colors.white : c.ink3,
                        ),
                      ),
              ),
              const SizedBox(width: 7),
              Icon(icon, size: 15, color: active ? c.ink : c.ink3),
              const SizedBox(width: 5),
              Text(
                label,
                style: onyxText(
                  size: 12.5,
                  weight: active ? FontWeight.w700 : FontWeight.w500,
                  color: active ? c.ink : c.ink3,
                ),
              ),
            ],
          ),
        ),
      );
    }

    Widget arrow() => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Icon(
            Icons.chevron_right,
            size: 16,
            color: c.ink3.withValues(alpha: 0.5),
          ),
        );

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 7, 14, 7),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: c.hairline, width: 0.6),
        ),
      ),
      child: Row(
        children: <Widget>[
          step(0, tr('资料输入'), Icons.upload_file_outlined),
          arrow(),
          step(1, tr('编辑'), Icons.account_tree_outlined),
          arrow(),
          step(2, tr('出图'), Icons.image_outlined),
          const Spacer(),
          if (_step > 0)
            OutlinedButton.icon(
              onPressed: () => setState(() => _step -= 1),
              icon: const Icon(Icons.arrow_back, size: 16),
              label: Text(tr('上一步')),
            ),
          if (_step < 2)
            FilledButton.tonalIcon(
              onPressed: () => setState(() => _step += 1),
              icon: const Icon(Icons.arrow_forward, size: 16),
              label: Text(tr('下一步')),
            ),
        ],
      ),
    );
  }

  Widget _buildTreePane(ThemeData theme) {
    return DefaultTabController(
      length: 3,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(6, 0, 10, 0),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: _onyxStyle ? Colors.transparent : theme.dividerColor,
                ),
              ),
            ),
            // 手机窄屏：固定 240 宽 TabBar + 两个文字按钮会右溢 13px →
            // TabBar 收缩 + 按钮收图标
            child: LayoutBuilder(
              builder: (context, c) {
                final narrowBar = c.maxWidth < 640;
                return Row(
                  children: [
                    Expanded(
                      child: TabBar(
                        isScrollable: narrowBar,
                        labelStyle: TextStyle(fontSize: narrowBar ? 12.5 : 13),
                        labelPadding: narrowBar
                            ? const EdgeInsets.symmetric(horizontal: 10)
                            : EdgeInsets.zero,
                        tabs: [
                          Tab(height: 38, text: tr('结构')),
                          Tab(height: 38, text: tr('JSON 编辑')),
                          Tab(height: 38, text: tr('批量')),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (narrowBar)
                      IconButton(
                        tooltip: tr('资料摘要：查看本次生成用的图片与补充说明'),
                        onPressed: _showMaterialSummary,
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.receipt_long_outlined, size: 18),
                      )
                    else
                      Tooltip(
                        message: tr('资料摘要：查看本次生成用的图片与补充说明'),
                        child: OutlinedButton.icon(
                          onPressed: _showMaterialSummary,
                          icon:
                              const Icon(Icons.receipt_long_outlined, size: 15),
                          label: Text(tr('资料摘要')),
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            textStyle: const TextStyle(fontSize: 11.5),
                          ),
                        ),
                      ),
                    if (!narrowBar && _report != null)
                      _reportChip(theme, _report!),
                    IconButton(
                      tooltip: tr('校验当前 JSON'),
                      onPressed: _jsonText.isEmpty ? null : _validateEditedJson,
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.rule_outlined, size: 18),
                    ),
                    IconButton(
                      tooltip: tr('导出编制 JSON'),
                      onPressed: _jsonText.isEmpty ? null : _exportJson,
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.download_outlined, size: 18),
                    ),
                  ],
                );
              },
            ),
          ),
          Expanded(
            child: TabBarView(
              children: [
                (_tree == null && _jsonText.isEmpty)
                    ? _emptyHint(theme, tr('生成后会在这里显示编制结构\n每个节点都会标注 SIDC 解读结果'))
                    : _buildStructureTab(theme),
                _buildJsonEditor(theme),
                _buildBatchTab(theme),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ==================== 批量处理 ====================

  /// 选择多张图片加入批量队列
  Future<void> _pickBatchImages() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['png', 'jpg', 'jpeg', 'webp', 'bmp'],
      allowMultiple: true,
      dialogTitle: '选择多张编制图（可多选）',
    );
    if (result == null || result.files.isEmpty) return;

    final queue = _batchQueue ??= BatchQueue(
      runner: _runBatchTask,
      onUpdate: (task, i, total) {
        if (mounted) setState(() {});
      },
    );

    final added = <BatchTask>[];
    for (final f in result.files) {
      if (f.path == null) continue;
      final name = f.name;
      added.add(
        BatchTask(
          id: '${DateTime.now().microsecondsSinceEpoch}_${added.length}',
          sourcePath: f.path!,
          displayName: name,
          extraText:
              _textCtrl.text.trim().isEmpty ? null : _textCtrl.text.trim(),
        ),
      );
    }
    queue.addAll(added);
    if (added.isNotEmpty) {
      widget.settings.lastDir = File(added.first.sourcePath).parent.path;
      await widget.settings.save();
    }
    AppLogger.instance.info('batch', '已加入 ${added.length} 个任务');
  }

  /// 单个批量任务的执行器：复用 OrbatPipeline 的 generate + render
  Future<BatchTaskResult> _runBatchTask(
    BatchTask task,
    void Function(String stage) onStage,
  ) async {
    final settings = widget.settings;
    final pipeline = OrbatPipeline(
      apiKey: settings.apiKey.trim(),
      model: settings.model,
      renderScriptPath: settings.renderScriptPath,
      apiBaseUrl: settings.apiBaseUrl,
      whiteBackground: settings.whiteBackground,
      forceChinese: settings.forceChinese,
      preferredCommandLevels: settings.commandLevels,
    );

    final img = File(task.sourcePath);
    if (!img.existsSync()) {
      return BatchTaskResult(ok: false, error: '文件不存在: ${task.sourcePath}');
    }

    // 输出目录 = 图片所在目录
    final outDir = img.parent.path;
    final baseName = _safeBaseName(task.displayName);
    final outputBase = '$outDir${Platform.pathSeparator}$baseName';

    onStage('generate');
    final gen = await pipeline.fromImage(
      img,
      extraText: task.extraText,
      onStage: (s, d) => AppLogger.instance.debug('batch', '$s: $d'),
    );
    if (gen.tree == null) {
      return BatchTaskResult(
        ok: false,
        error: gen.error ?? '识图失败',
        outputBase: outputBase,
      );
    }

    final jsonPath = '$outputBase.json';
    await File(jsonPath)
        .writeAsString(gen.rawJson ?? normalizeTreeJson(gen.tree!));

    onStage('render');
    final r = await pipeline.render(
      gen.tree!,
      outputBase: outputBase,
      onStage: (s, d) => AppLogger.instance.debug('batch', '$s: $d'),
    );

    return BatchTaskResult(
      ok: r.ok,
      nodeCount: gen.tree!.count,
      outputBase: outputBase,
      pngPath: r.pngPath,
      svgPath: r.svgPath,
      jsonPath: jsonPath,
      error: r.error,
    );
  }

  String _safeBaseName(String fileName) {
    var s = fileName.replaceAll(RegExp(r'\.[^.]+$'), '');
    s = s.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final now = DateTime.now();
    final d = '${now.year}${now.month.toString().padLeft(2, '0')}'
        '${now.day.toString().padLeft(2, '0')}';
    return '${d}_$s';
  }

  Future<void> _startBatch() async {
    final queue = _batchQueue;
    if (queue == null || queue.tasks.isEmpty) {
      _snack(tr('请先添加图片'));
      return;
    }
    if (queue.isRunning) return;
    setState(() => _batchBusy = true);
    try {
      await queue.run();
    } finally {
      if (mounted) setState(() => _batchBusy = false);
    }
    if (mounted) {
      final s = queue;
      _snack('批量完成：成功 ${s.doneCount}，失败 ${s.failedCount}');
    }
  }

  Future<void> _retryBatchTask(String id) async {
    final queue = _batchQueue;
    if (queue == null || queue.isRunning) return;
    setState(() => _batchBusy = true);
    try {
      await queue.retry(id);
    } finally {
      if (mounted) setState(() => _batchBusy = false);
    }
  }

  /// 用某次批量结果替换当前树，并保存上一版供对比
  void _loadBatchResult(BatchTask task) {
    if (task.jsonPath == null || !File(task.jsonPath!).existsSync()) return;
    final parsed = parseTreeJson(File(task.jsonPath!).readAsStringSync());
    if (parsed == null) {
      _snack(tr('无法读取该结果'));
      return;
    }
    setState(() {
      _previousTree = _tree;
      _tree = parsed;
      _report = OrbatValidator.validate(parsed);
      _jsonText = normalizeTreeJson(parsed);
      _jsonCtrl.text = _jsonText;
      _pngPath = task.pngPath;
      _svgPath = task.svgPath;
      _lastDiff = TreeDiffer.compare(_previousTree, parsed);
    });
    _snack(tr('已载入结果，切到「结构」查看'));
  }

  /// 显示最近一次载入的差异
  Future<void> _showDiff() async {
    final diff = _lastDiff;
    if (diff == null) {
      _snack(tr('还没有可对比的结果（先从批量列表载入一个）'));
      return;
    }
    if (diff.isEmpty) {
      _snack(tr('两次结果没有差异'));
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        final colors = {
          DiffKind.added: Colors.green,
          DiffKind.removed: Colors.red,
          DiffKind.renamed: Colors.orange,
          DiffKind.sidcChanged: Colors.purple,
          DiffKind.noteChanged: Colors.teal,
          DiffKind.moved: Colors.blue,
        };
        return AlertDialog(
          title: Text('结果对比（${diff.items.length} 处差异）'),
          content: SizedBox(
            width: 620,
            height: 420,
            child: ListView.builder(
              itemCount: diff.items.length,
              itemBuilder: (_, i) {
                final it = diff.items[i];
                return ListTile(
                  dense: true,
                  leading: Icon(Icons.circle, size: 10, color: colors[it.kind]),
                  title: Text(
                    '${it.label}: ${it.name}',
                    style: const TextStyle(fontSize: 12),
                  ),
                  subtitle: Text(
                    it.oldValue != null && it.newValue != null
                        ? '${it.oldValue} → ${it.newValue}'
                        : it.path,
                    style: TextStyle(fontSize: 11, color: theme.hintColor),
                  ),
                );
              },
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(tr('关闭')),
            ),
          ],
        );
      },
    );
  }

  Widget _buildBatchTab(ThemeData theme) {
    final queue = _batchQueue;
    final tasks = queue?.tasks ?? const <BatchTask>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: theme.dividerColor)),
          ),
          child: Row(
            children: [
              TextButton.icon(
                onPressed: _batchBusy ? null : _pickBatchImages,
                icon: const Icon(Icons.add_photo_alternate_outlined, size: 16),
                label: Text(tr('添加图片')),
              ),
              const SizedBox(width: 6),
              FilledButton.icon(
                onPressed: (_batchBusy || tasks.isEmpty) ? null : _startBatch,
                icon: const Icon(Icons.play_arrow, size: 16),
                label: Text(_batchBusy ? tr('处理中…') : tr('开始批量')),
              ),
              if (_batchBusy)
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: TextButton(
                    onPressed: () => setState(() => queue?.cancel()),
                    child: Text(tr('取消')),
                  ),
                ),
              const Spacer(),
              if (queue != null && tasks.isNotEmpty)
                Text(
                  '${queue.doneCount}/${tasks.length} 完成 · 失败 ${queue.failedCount}',
                  style: theme.textTheme.bodySmall,
                ),
              if (_lastDiff != null) ...[
                const SizedBox(width: 8),
                TextButton.icon(
                  onPressed: _showDiff,
                  icon: const Icon(Icons.compare_arrows, size: 16),
                  label: Text(tr('对比')),
                ),
              ],
              if (tasks.isNotEmpty)
                IconButton(
                  tooltip: tr('清空列表'),
                  onPressed: _batchBusy
                      ? null
                      : () => setState(() {
                            queue?.clear();
                            _lastDiff = null;
                          }),
                  icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                ),
            ],
          ),
        ),
        if (tasks.isEmpty)
          Expanded(
            child: _emptyHint(
              theme,
              tr(
                '批量识图 + 自动出图\n\n'
                '点「添加图片」一次选多张，程序会串行处理：\n'
                '· 每张自动生成 JSON + PNG + SVG，存到图片同目录\n'
                '· 失败的可单独重试，不影响其他任务\n'
                '· 点击已完成的结果可载入到左侧，再点「对比」看差异',
              ),
            ),
          )
        else
          Expanded(
            child: ListView.builder(
              itemCount: tasks.length,
              itemBuilder: (_, i) {
                final t = tasks[i];
                final color = switch (t.status) {
                  BatchStatus.done => Colors.green,
                  BatchStatus.failed => Colors.red,
                  BatchStatus.running ||
                  BatchStatus.generating ||
                  BatchStatus.rendering =>
                    Colors.blue,
                  BatchStatus.skipped => Colors.grey,
                  BatchStatus.pending => theme.hintColor,
                };
                final statusText = switch (t.status) {
                  BatchStatus.pending => '等待',
                  BatchStatus.running => t.stage.isEmpty ? '准备' : t.stage,
                  BatchStatus.generating => '识图中',
                  BatchStatus.rendering => '出图中',
                  BatchStatus.done => '完成 · ${t.nodeCount ?? 0} 节点',
                  BatchStatus.failed => '失败',
                  BatchStatus.skipped => '跳过',
                };
                return Card(
                  margin: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  child: ListTile(
                    dense: true,
                    leading: CircleAvatar(
                      radius: 10,
                      backgroundColor: color.withValues(alpha: 0.2),
                      child: Icon(
                        t.status == BatchStatus.done
                            ? Icons.check
                            : t.status == BatchStatus.failed
                                ? Icons.close
                                : Icons.schedule,
                        size: 12,
                        color: color,
                      ),
                    ),
                    title: Text(
                      t.displayName,
                      style: const TextStyle(fontSize: 13),
                    ),
                    subtitle: Text(
                      t.error ??
                          '$statusText · ${(t.elapsedMs / 1000).toStringAsFixed(1)}s'
                              '${t.attempts > 1 ? " · 第${t.attempts}次" : ""}',
                      style: TextStyle(fontSize: 11, color: color),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (t.status == BatchStatus.failed)
                          IconButton(
                            tooltip: tr('重试这一张'),
                            onPressed:
                                _batchBusy ? null : () => _retryBatchTask(t.id),
                            icon: const Icon(Icons.replay, size: 18),
                          ),
                        if (t.status == BatchStatus.done && t.jsonPath != null)
                          IconButton(
                            tooltip: tr('载入这个结果'),
                            onPressed: () => _loadBatchResult(t),
                            icon: const Icon(Icons.open_in_new, size: 18),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _buildStructureTab(ThemeData theme) {
    final tree = _tree ?? parseTreeJson(_jsonText);
    if (tree == null) {
      return _emptyHint(theme, tr('JSON 无法解析为编制树\n请切到「JSON 编辑」检查语法'));
    }
    final report = _tree != null ? _report : OrbatValidator.validate(tree);
    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
          child: Row(
            children: <Widget>[
              _buildStructureViewToggle(),
              const SizedBox(width: 10),
              _buildHqPicker(tree),
              const Spacer(),
              IconButton(
                tooltip: tr('撤销'),
                visualDensity: VisualDensity.compact,
                onPressed: _history.canUndo ? _undo : null,
                icon: const Icon(Icons.undo, size: 18),
              ),
              IconButton(
                tooltip: tr('重做'),
                visualDensity: VisualDensity.compact,
                onPressed: _history.canRedo ? _redo : null,
                icon: const Icon(Icons.redo, size: 18),
              ),
              if (_dirty) ...<Widget>[
                const SizedBox(width: 2),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: context.onyx.accent.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(OnyxRadii.full),
                  ),
                  child: Text(
                    tr('未出图'),
                    style: onyxText(
                      size: 10,
                      color: context.onyx.accent,
                      weight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
              const SizedBox(width: 6),
              Text(
                '${tree.count} ${tr('节点')}',
                style: onyxText(size: 11, color: context.onyx.ink3),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 4),
          child: Text(
            tr('点「▸ N 下属」展开下级 · 按住卡片拖动（或点握把）改层级/顺序'),
            style: onyxText(size: 10, color: context.onyx.ink3),
          ),
        ),
        Expanded(
          child: _structureView == 'graph'
              ? StructureGraphView(
                  root: tree,
                  report: report,
                  selectedPath: _focusPath,
                  revision: _treeRevision,
                  onSelect: (node, path) {
                    setState(() => _focusPath = path);
                  },
                  onMove: _handleMove,
                  onMoveDialog: _showMoveDialog,
                  onEdit: _editNode,
                  onContextMenu: _showNodeMenu,
                  revealPath: _revealPath,
                  hqName: _structureHq,
                  canEdit: _tree != null && !_busy,
                )
              : TreeView(
                  root: tree,
                  report: report,
                  focusPath: _focusPath,
                  onEditNode: _editNode,
                  onContextMenu: _showNodeMenu,
                  onMoveRequest: (n, p) => _showMoveDialog(n),
                ),
        ),
      ],
    );
  }

  Widget _buildStructureViewToggle() {
    final c = context.onyx;
    Widget seg(String id, IconData icon, String label) {
      final bool selected = _structureView == id;
      return InkWell(
        borderRadius: BorderRadius.circular(OnyxRadii.full),
        onTap: () => setState(() => _structureView = id),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: selected ? c.key : Colors.transparent,
            borderRadius: BorderRadius.circular(OnyxRadii.full),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, size: 14, color: selected ? c.ink : c.ink3),
              const SizedBox(width: 4),
              Text(
                label,
                style: onyxText(
                  size: 12,
                  weight: FontWeight.w700,
                  color: selected ? c.ink : c.ink3,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: c.sheet,
        borderRadius: BorderRadius.circular(OnyxRadii.full),
        border: Border.all(color: c.hairline, width: 0.5),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          seg('graph', Icons.account_tree_outlined, tr('图')),
          seg('list', Icons.view_list_outlined, tr('列表')),
        ],
      ),
    );
  }

  /// 选择一级 HQ 单位（默认无）。只影响结构图排版，不改 JSON。
  Widget _buildHqPicker(OrbatNode tree) {
    final c = context.onyx;
    final List<String> names = tree.children
        .map((e) => e.uniqueDesignation.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final String value = (_structureHq != null && names.contains(_structureHq))
        ? _structureHq!
        : '__none__';
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(tr('HQ'), style: onyxText(size: 10, color: c.ink3)),
        const SizedBox(width: 4),
        SizedBox(
          width: 170,
          height: 28,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: c.sheet,
              borderRadius: BorderRadius.circular(OnyxRadii.full),
              border: Border.all(color: c.hairline, width: 0.5),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: value,
                isExpanded: true,
                isDense: true,
                borderRadius: BorderRadius.circular(10),
                icon: Icon(Icons.expand_more, size: 15, color: c.ink3),
                style: onyxText(size: 11, color: c.ink),
                items: <DropdownMenuItem<String>>[
                  DropdownMenuItem<String>(
                    value: '__none__',
                    child: Text(tr('无')),
                  ),
                  for (final String n in names)
                    DropdownMenuItem<String>(
                      value: n,
                      child: Text(n, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (String? v) => setState(() {
                  _structureHq = (v == null || v == '__none__') ? null : v;
                }),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// P2：图/列表拖拽的落点处理。先应用 → 校验 → 红牌增加则回滚。
  void _handleMove(OrbatNode node, OrbatNode target, DropMode mode) {
    final tree = _tree;
    if (tree == null) {
      _snack(tr('先载入或生成编制树，再拖动编辑'));
      return;
    }
    final ValidationReport before = OrbatValidator.validate(tree);
    late final TreeMove move;
    try {
      move = planMove(root: tree, node: node, target: target, mode: mode);
    } catch (e) {
      _snack(tr('不能这样移动：') + '$e');
      return;
    }
    move.apply();
    final ValidationReport after = OrbatValidator.validate(tree);
    if (after.redCount > before.redCount) {
      move.revert();
      final List<ValidationIssue> reds =
          after.issues.where((i) => i.level == 'red').toList();
      final String reason =
          reds.isNotEmpty ? reds.first.message : tr('结构校验未通过');
      _snack(tr('不能这样移动：') + reason);
      return;
    }
    _history.push(move);
    _applyTreeState(tree, after, focusPath: pathOf(tree, node));
    _snack(tf('已移动「{n}」', {'n': node.uniqueDesignation}));
  }

  /// 拖拽的可靠兜底：握把按钮 → 选目标 → 选方式 → 与拖拽同一套校验/撤销。
  Future<void> _showMoveDialog(OrbatNode source) async {
    final tree = _tree;
    if (tree == null) return;
    final rows = <({OrbatNode node, int depth})>[];
    void walk(OrbatNode n, int depth) {
      if (!identical(n, source) && !isDescendant(source, n)) {
        rows.add((node: n, depth: depth));
      }
      for (final c in n.children) {
        walk(c, depth + 1);
      }
    }

    walk(tree, 0);
    if (rows.isEmpty) return;
    final target = await showDialog<OrbatNode>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('移动到…')),
        content: SizedBox(
          width: _dialogW(560),
          height: 420,
          child: ListView.builder(
            itemCount: rows.length,
            itemBuilder: (c, i) {
              final r = rows[i];
              return ListTile(
                dense: true,
                contentPadding: EdgeInsets.only(left: 8.0 + r.depth * 14),
                title: Text(
                  r.node.uniqueDesignation,
                  style: onyxText(size: 13, color: context.onyx.ink),
                ),
                subtitle: r.node.children.isEmpty
                    ? null
                    : Text(
                        ' ',
                        style: onyxText(size: 10, color: context.onyx.ink3),
                      ),
                onTap: () => Navigator.of(ctx).pop(r.node),
              );
            },
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(tr('取消')),
          ),
        ],
      ),
    );
    if (target == null || !mounted) return;
    final DropMode? mode = await showDialog<DropMode>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(tf('把「{n}」放到「{t}」', {
          'n': source.uniqueDesignation,
          't': target.uniqueDesignation,
        })),
        children: <Widget>[
          SimpleDialogOption(
            onPressed: () => Navigator.of(ctx).pop(DropMode.child),
            child: Text(tr('成为其下级')),
          ),
          if (!identical(target, tree))
            SimpleDialogOption(
              onPressed: () => Navigator.of(ctx).pop(DropMode.before),
              child: Text(tr('插到它前面')),
            ),
          if (!identical(target, tree))
            SimpleDialogOption(
              onPressed: () => Navigator.of(ctx).pop(DropMode.after),
              child: Text(tr('插到它后面')),
            ),
        ],
      ),
    );
    if (mode != null && mounted) _handleMove(source, target, mode);
  }

  void _undo() {
    final TreeEdit? move = _history.undo();
    if (move == null) return;
    if (_tree == null || !identical(move.root, _tree)) {
      _history.clear();
      return;
    }
    _applyTreeState(
      _tree!,
      OrbatValidator.validate(_tree!),
    );
  }

  void _redo() {
    final TreeEdit? move = _history.redo();
    if (move == null) return;
    if (_tree == null || !identical(move.root, _tree)) {
      _history.clear();
      return;
    }
    _applyTreeState(
      _tree!,
      OrbatValidator.validate(_tree!),
    );
  }

  void _applyTreeState(
    OrbatNode tree,
    ValidationReport report, {
    String? focusPath,
  }) {
    final String levels = tree.commandLevels.trim() == '2' ? '2' : '3';
    setState(() {
      _report = report;
      _jsonText = normalizeTreeJson(tree, commandLevels: levels);
      _dirty = true;
      _treeRevision++;
      if (focusPath != null) _focusPath = focusPath;
    });
  }

  /// 从 JSON 面板挑一个单位来编辑
  Future<void> _pickNodeToEdit() async {
    final tree = _tree;
    if (tree == null) {
      _snack(tr('还没有编制树，先识图或载入 JSON'));
      return;
    }
    final rows = <({OrbatNode node, String path, int depth})>[];
    void walk(OrbatNode n, String path, int depth) {
      rows.add((node: n, path: path, depth: depth));
      for (final c in n.children) {
        walk(c, '$path/${escapePathSeg(c.uniqueDesignation)}', depth + 1);
      }
    }

    walk(tree, '根', 0);
    final picked = await showDialog<({OrbatNode node, String path})>(
      context: context,
      builder: (ctx) {
        final query = ValueNotifier<String>('');
        return AlertDialog(
          title: Text(tr('选择一个单位')),
          content: SizedBox(
            width: _dialogW(560),
            height: 420,
            child: Column(
              children: [
                TextField(
                  autofocus: true,
                  decoration: InputDecoration(
                    isDense: true,
                    prefixIcon: Icon(Icons.search, size: 18),
                    hintText: tr('按名称筛选…'),
                  ),
                  onChanged: (v) => query.value = v.trim().toLowerCase(),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: ValueListenableBuilder<String>(
                    valueListenable: query,
                    builder: (ctx2, q, _) {
                      final shown = q.isEmpty
                          ? rows
                          : rows
                              .where(
                                (r) => r.node.uniqueDesignation
                                    .toLowerCase()
                                    .contains(q),
                              )
                              .toList();
                      return ListView.builder(
                        itemCount: shown.length,
                        itemBuilder: (ctx3, i) {
                          final r = shown[i];
                          return InkWell(
                            onTap: () => Navigator.of(ctx)
                                .pop((node: r.node, path: r.path)),
                            child: Padding(
                              padding: EdgeInsets.only(
                                left: 8.0 + r.depth * 14,
                                top: 7,
                                bottom: 7,
                                right: 8,
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      tr(
                                        r.node.uniqueDesignation.isEmpty
                                            ? '(无名)'
                                            : r.node.uniqueDesignation,
                                      ),
                                      style: const TextStyle(fontSize: 13),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  if (r.node.additionalInformation.isNotEmpty)
                                    Flexible(
                                      child: Text(
                                        r.node.additionalInformation,
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: Theme.of(ctx3).hintColor,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(tr('取消')),
            ),
          ],
        );
      },
    );
    if (picked != null && mounted) {
      await _editNode(picked.node, picked.path);
    }
  }

  /// 编辑单个单位的名称 / 注释 / 编码（补丁式写回树）
  /// 右键菜单：编辑 / 新增下级 / 新增同级 / 删除。
  Future<void> _showNodeMenu(
    OrbatNode node,
    String path,
    Offset globalPosition,
  ) async {
    final bool isRoot = path == '根';
    final String? choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(
        globalPosition.dx,
        globalPosition.dy,
        globalPosition.dx,
        globalPosition.dy,
      ),
      items: <PopupMenuEntry<String>>[
        PopupMenuItem<String>(
          value: 'edit',
          child: Text(tr('编辑…')),
        ),
        PopupMenuItem<String>(
          value: 'addChild',
          child: Text(tr('新增下级')),
        ),
        if (!isRoot)
          PopupMenuItem<String>(
            value: 'addSibling',
            child: Text(tr('新增同级')),
          ),
        if (!isRoot) const PopupMenuDivider(),
        if (!isRoot)
          PopupMenuItem<String>(
            value: 'delete',
            child: Text(tr('删除…')),
          ),
      ],
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case 'edit':
        await _editNode(node, path);
      case 'addChild':
        await _addChild(node, path);
      case 'addSibling':
        await _addSibling(node, path);
      case 'delete':
        await _deleteNode(node, path);
    }
  }

  Future<void> _deleteNode(OrbatNode node, String path) async {
    final tree = _tree;
    if (tree == null || path == '根') return;
    final OrbatNode? parent = parentOfPath(tree, path);
    if (parent == null) return;
    final int subs = node.count - 1;
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext c) => AlertDialog(
        title: Text(tr('删除单位')),
        content: Text(
          subs > 0
              ? '确定要删除「${node.uniqueDesignation}」单位吗？\n将同时删除 $subs 个下级单位。'
              : '确定要删除「${node.uniqueDesignation}」单位吗？',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(c).pop(false),
            child: Text(tr('取消')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(c).pop(true),
            child: Text(tr('确定')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final int index = parent.children.indexOf(node);
    final NodeRemove edit =
        NodeRemove(root: tree, parent: parent, index: index, node: node);
    edit.apply();
    _history.push(edit);
    _focusPath = null;
    _applyTreeState(tree, OrbatValidator.validate(tree));
    _appendLog('已删除单位：$path（含 $subs 个下级）');
    _snack('已删除：${node.uniqueDesignation}');
  }

  OrbatNode _newUnitNode(String name) => OrbatNode(
        uniqueDesignation: name,
        additionalInformation: '',
        sidc: Sidc(echelon: '15', entity: '121100').build(),
      );

  Future<void> _addChild(OrbatNode parent, String path) async {
    final tree = _tree;
    if (tree == null) return;
    final String name = uniqueChildName(parent, tr('新单位'));
    final OrbatNode child = _newUnitNode(name);
    final NodeInsert edit = NodeInsert(
      root: tree,
      parent: parent,
      index: parent.children.length,
      node: child,
    );
    edit.apply();
    _history.push(edit);
    setState(() => _revealPath = path);
    _applyTreeState(tree, OrbatValidator.validate(tree));
    _appendLog('新增下级：$path/$name');
    await _editNode(child, '$path/${escapePathSeg(name)}');
    // 展开只生效这一次，之后允许用户重新收起。
    if (mounted) setState(() => _revealPath = null);
  }

  Future<void> _addSibling(OrbatNode node, String path) async {
    final tree = _tree;
    if (tree == null || path == '根') return;
    final OrbatNode? parent = parentOfPath(tree, path);
    if (parent == null) return;
    final String parentPath = pathOf(tree, parent);
    final String name = uniqueChildName(parent, tr('新单位'));
    final OrbatNode sibling = _newUnitNode(name);
    final int index = parent.children.indexOf(node) + 1;
    final NodeInsert edit = NodeInsert(
      root: tree,
      parent: parent,
      index: index,
      node: sibling,
    );
    edit.apply();
    _history.push(edit);
    _applyTreeState(tree, OrbatValidator.validate(tree));
    _appendLog('新增同级：$parentPath/$name');
    await _editNode(sibling, '$parentPath/${escapePathSeg(name)}');
  }

  Future<void> _editNode(OrbatNode node, String path) async {
    final Sidc? cur = Sidc.parse(node.sidc);
    final String symbolSet = cur?.symbolSet ?? '10';
    final String typeMod = cur?.typeMod ?? '00';
    final String mobilityMod = cur?.mobilityMod ?? '00';
    final String sectorMod = cur?.sectorMod ?? '00';

    final nameCtrl = TextEditingController(text: node.uniqueDesignation);
    final noteCtrl = TextEditingController(text: node.additionalInformation);

    String echelon = cur?.echelon ?? '15';
    if (!kEchelon.containsKey(echelon)) echelon = '15';
    String entity = cur?.entity ?? '121100';

    const String customCat = '__custom__';
    String category = '';
    for (final ({String name, List<(String, String)> items}) cat
        in kSymbolCategories) {
      if (cat.items.any(((String, String) e) => e.$1 == entity)) {
        category = cat.name;
        break;
      }
    }
    if (category.isEmpty) category = customCat;

    List<(String, String)> itemsFor(String cat) {
      if (cat == customCat) {
        return <(String, String)>[
          (entity, '${kEntity[entity] ?? entity}（当前）'),
        ];
      }
      for (final ({String name, List<(String, String)> items}) c
          in kSymbolCategories) {
        if (c.name == cat) return c.items;
      }
      return kSymbolCategories.first.items;
    }

    final InputBorder border =
        _onyxStyle ? InputBorder.none : const OutlineInputBorder();

    String? errorText;
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => StatefulBuilder(
        builder: (BuildContext ctx2, StateSetter setD) {
          final usage = measureNote(noteCtrl.text);
          final List<(String, String)> items = itemsFor(category);
          final String sidcPreview = Sidc(
            symbolSet: symbolSet,
            echelon: echelon,
            entity: entity,
            typeMod: typeMod,
            mobilityMod: mobilityMod,
            sectorMod: sectorMod,
          ).build();
          return AlertDialog(
            title: Text(tr('编辑单位')),
            content: SizedBox(
              width: 580,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text(
                      path,
                      style: TextStyle(
                        fontSize: 11,
                        color: Theme.of(ctx2).hintColor,
                        fontFamily: 'Consolas',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: nameCtrl,
                      decoration: InputDecoration(
                        labelText: tr('单位名称 / 番号'),
                        isDense: true,
                        border: border,
                        helperText: tr('名称里不能有「空格+左括号」（渲染器会卡死）'),
                        helperStyle: const TextStyle(fontSize: 11),
                      ),
                    ),
                    if (errorText != null) ...<Widget>[
                      const SizedBox(height: 4),
                      Text(
                        errorText!,
                        style: const TextStyle(
                          fontSize: 11,
                          color: Color(0xFFC4553A),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    TextField(
                      controller: noteCtrl,
                      onChanged: (_) => setD(() {}),
                      decoration: InputDecoration(
                        labelText: tr('注释（驻地或职能短名）'),
                        isDense: true,
                        border: border,
                        helperText:
                            '上限 $kNoteMaxCjk 汉字 / $kNoteMaxLetters 字母 · 当前 ${usage.label}',
                        helperStyle: TextStyle(
                          fontSize: 11,
                          color: usage.ok ? null : Colors.orange,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    DropdownButtonFormField<String>(
                      initialValue: echelon,
                      decoration: InputDecoration(
                        labelText: tr('规模（梯队）'),
                        isDense: true,
                        border: border,
                      ),
                      items: <DropdownMenuItem<String>>[
                        for (final MapEntry<String, String> e
                            in kEchelon.entries)
                          DropdownMenuItem<String>(
                            value: e.key,
                            child: Text(
                              '${e.value}（${e.key}）',
                              style: const TextStyle(fontSize: 13),
                            ),
                          ),
                      ],
                      onChanged: (String? v) {
                        if (v == null) return;
                        setD(() => echelon = v);
                      },
                    ),
                    const SizedBox(height: 14),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Expanded(
                          flex: 4,
                          child: DropdownButtonFormField<String>(
                            initialValue: category,
                            decoration: InputDecoration(
                              labelText: tr('图标大类'),
                              isDense: true,
                              border: border,
                            ),
                            items: <DropdownMenuItem<String>>[
                              for (final ({
                                String name,
                                List<(String, String)> items
                              }) cat in kSymbolCategories)
                                DropdownMenuItem<String>(
                                  value: cat.name,
                                  child: Text(cat.name,
                                      style: const TextStyle(fontSize: 13)),
                                ),
                              if (category == customCat)
                                DropdownMenuItem<String>(
                                  value: customCat,
                                  child: Text(tr('当前（未分类）'),
                                      style: const TextStyle(fontSize: 13)),
                                ),
                            ],
                            onChanged: (String? v) {
                              if (v == null) return;
                              setD(() {
                                category = v;
                                entity = itemsFor(v).first.$1;
                              });
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 5,
                          child: DropdownButtonFormField<String>(
                            initialValue: entity,
                            decoration: InputDecoration(
                              labelText: tr('图标'),
                              isDense: true,
                              border: border,
                            ),
                            items: <DropdownMenuItem<String>>[
                              for (final (String code, String label) in items)
                                DropdownMenuItem<String>(
                                  value: code,
                                  child: Row(
                                    children: <Widget>[
                                      if (symbolAssetForEntity(code) != null)
                                        Image.asset(
                                          symbolAssetForEntity(code)!,
                                          width: 30,
                                          height: 22,
                                          fit: BoxFit.contain,
                                        )
                                      else
                                        Container(
                                          width: 30,
                                          height: 22,
                                          color: const Color(0xFFDFDCD4),
                                        ),
                                      const SizedBox(width: 8),
                                      Flexible(
                                        child: Text(
                                          label,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(fontSize: 13),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                            onChanged: (String? v) {
                              if (v == null) return;
                              setD(() => entity = v);
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'SIDC：$sidcPreview',
                      style: TextStyle(
                        fontFamily: 'Consolas',
                        fontSize: 11.5,
                        color: Theme.of(ctx2).hintColor,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(ctx2).pop(false),
                child: Text(tr('取消')),
              ),
              FilledButton(
                onPressed: () {
                  final String nm = nameCtrl.text.trim();
                  if (nm.isEmpty) {
                    setD(() => errorText = '名称不能为空');
                    return;
                  }
                  final OrbatNode? parent = parentOfPath(_tree!, path);
                  final bool dup = parent != null &&
                      parent.children.any((OrbatNode c) =>
                          !identical(c, node) &&
                          c.uniqueDesignation.trim() == nm);
                  if (dup) {
                    setD(() => errorText = '同级已有同名单位，请换一个名称');
                    return;
                  }
                  Navigator.of(ctx2).pop(true);
                },
                child: Text(tr('保存')),
              ),
            ],
          );
        },
      ),
    );
    if (ok != true || !mounted) return;
    final String newSidc = Sidc(
      symbolSet: symbolSet,
      echelon: echelon,
      entity: entity,
      typeMod: typeMod,
      mobilityMod: mobilityMod,
      sectorMod: sectorMod,
    ).build();
    await _applyNodeEdit(
      path,
      node,
      nameCtrl.text.trim(),
      noteCtrl.text.trim(),
      newSidc,
    );
  }

  /// 编辑结果作为补丁写回树，并同步 JSON 文本与校验结果
  Future<void> _applyNodeEdit(
    String path,
    OrbatNode original,
    String name,
    String note,
    String sidc,
  ) async {
    final tree = _tree;
    if (tree == null) return;
    final patch = NodePatch(
      path: path,
      name: name != original.uniqueDesignation ? name : null,
      note: note != original.additionalInformation ? note : null,
      sidc: sidc != original.sidc ? sidc : null,
    );
    if (patch.isEmpty) {
      _snack(tr('没有改动'));
      return;
    }
    final res = applyPatches(tree, [patch]);
    if (!res.ok) {
      _snack(tr('路径未命中，未修改（树可能已变化，请刷新后重试）'));
      return;
    }
    final fixed = OrbatAutoFix.apply(res.tree);
    final report = OrbatValidator.validate(fixed);
    setState(() {
      _tree = fixed;
      _report = report;
      _jsonText = normalizeTreeJson(fixed);
      _jsonCtrl.text = _jsonText;
      _focusPath = null;
    });
    _appendLog('已修改单位：$path（红牌 ${report.redCount}，警告 ${report.warnCount}）');
    _snack('已保存：$path');
  }

  Widget _buildJsonEditor(ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.info_outline, size: 13, color: theme.hintColor),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  tr('可以直接改下面的文本；也可以点右侧按单位改名称/注释（会同步回树）'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 11,
                    color: theme.hintColor,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              TextButton.icon(
                onPressed: _tree == null ? null : _pickNodeToEdit,
                icon: const Icon(Icons.edit_note, size: 16),
                label: Text(tr('按单位编辑'), style: const TextStyle(fontSize: 12)),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Expanded(
            child: TextField(
              controller: _jsonCtrl,
              maxLines: null,
              expands: true,
              textAlignVertical: TextAlignVertical.top,
              style: const TextStyle(
                fontFamily: 'Consolas',
                fontSize: 12,
                height: 1.5,
              ),
              decoration: InputDecoration(
                border:
                    _onyxStyle ? InputBorder.none : const OutlineInputBorder(),
                contentPadding: const EdgeInsets.all(10),
                hintText: tr('生成的 JSON 会出现在这里，可直接修改后点「校验」或「出图」'),
                helperText: tr('修改后会以文本为准出图；点「校验」可检查红牌问题'),
                helperStyle: TextStyle(fontSize: 11, color: theme.hintColor),
              ),
              onChanged: (v) => _jsonText = v,
            ),
          ),
        ],
      ),
    );
  }

  /// 校验结果 chip：点击展开问题列表，点某条可跳到树节点并高亮
  Widget _reportChip(ThemeData theme, ValidationReport report) {
    final ok = report.ok;
    final color = ok ? Colors.green : Colors.red;
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: () => _showValidationIssues(report),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: color.withValues(alpha: 0.4)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.info_outline, size: 12, color: color),
            const SizedBox(width: 4),
            Text(
              '${report.nodeCount} 节点 · 红牌 ${report.redCount} · 警告 ${report.warnCount}',
              style: TextStyle(fontSize: 11, color: color),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showValidationIssues(ValidationReport report) async {
    if (report.issues.isEmpty) {
      _snack(tr('没有校验问题'));
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        return AlertDialog(
          title: Text(tf('校验问题（{n}）', {'n': report.issues.length})),
          content: SizedBox(
            width: 620,
            height: 420,
            child: ListView.builder(
              itemCount: report.issues.length,
              itemBuilder: (_, i) {
                final issue = report.issues[i];
                final red = issue.level == 'red';
                final c = red ? Colors.red : Colors.orange;
                return ListTile(
                  dense: true,
                  leading: Icon(
                    red ? Icons.error_outline : Icons.warning_amber_outlined,
                    size: 18,
                    color: c,
                  ),
                  title: Text(
                    issue.message,
                    style: const TextStyle(fontSize: 12),
                  ),
                  subtitle: Text(
                    issue.path,
                    style: TextStyle(
                      fontSize: 10,
                      fontFamily: 'monospace',
                      color: theme.hintColor,
                    ),
                  ),
                  onTap: () {
                    setState(() => _focusPath = issue.path);
                    Navigator.pop(ctx);
                  },
                );
              },
            ),
          ),
          actions: [
            if (_focusPath != null)
              TextButton(
                onPressed: () {
                  setState(() => _focusPath = null);
                  Navigator.pop(ctx);
                },
                child: Text(tr('清除高亮')),
              ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(tr('关闭')),
            ),
          ],
        );
      },
    );
  }

  bool get _showProgressPanel =>
      _rendering || _renderStageName == '失败' || _renderStageName == '异常';

  /// 产物勾选 chip
  Widget _outputChip(
    String label,
    bool value,
    Future<void> Function(bool) onChanged,
  ) {
    return FilterChip(
      label: Text(label, style: const TextStyle(fontSize: 11)),
      selected: value,
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      onSelected: _busy ? null : onChanged,
    );
  }

  /// 更改输出目录（GUI 用；CLI 用输入目录）
  Future<void> _pickOutputDir() async {
    final result = await FilePicker.platform.getDirectoryPath(
      dialogTitle: '选择输出目录（JSON / PNG / SVG 保存位置）',
      initialDirectory: outputDir,
    );
    if (result == null || result.isEmpty) return;
    setState(() => widget.settings.outputDir = result);
    await widget.settings.save();
    AppLogger.instance.info('ui', '输出目录已改为: $result');
    _snack(tf('输出目录：{p}', {'p': result}));
  }

  Widget _buildPreviewPane(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: _onyxStyle ? Colors.transparent : theme.dividerColor,
              ),
            ),
          ),
          // 窄窗口自适应：预览栏被拖窄时，右侧按钮收成图标（Tooltip 保留说明），
          // 否则「导出 PNG / 复制 PNG」会被窗口边缘裁掉。
          child: LayoutBuilder(
            builder: (context, constraints) {
              final compact = constraints.maxWidth < 560;
              final hideTitle = constraints.maxWidth < 430;
              // Wrap：手机窄屏放不下时自动换行，桌面宽屏仍是一行（原来 Row 会溢出 29px）
              return Wrap(
                spacing: 2,
                runSpacing: 2,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (!hideTitle) ...[
                    Text(tr('出图成品'), style: theme.textTheme.titleSmall),
                    const SizedBox(width: 8),
                  ],
                  // 产物勾选：决定出图时输出哪些文件
                  _outputChip('JSON', widget.settings.emitJson, (v) async {
                    setState(() => widget.settings.emitJson = v);
                    await widget.settings.save();
                  }),
                  const SizedBox(width: 2),
                  _outputChip('PNG', widget.settings.emitPng, (v) async {
                    setState(() => widget.settings.emitPng = v);
                    await widget.settings.save();
                  }),
                  const SizedBox(width: 2),
                  _outputChip('SVG', widget.settings.emitSvg, (v) async {
                    setState(() => widget.settings.emitSvg = v);
                    await widget.settings.save();
                  }),
                  const SizedBox(width: 8),
                  // 白色背景开关
                  Tooltip(
                    message: tr('开=白底 PNG；关=透明底（仅线上兼容出图生效）'),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          tr('白底'),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: widget.settings.whiteBackground
                                ? null
                                : theme.hintColor,
                          ),
                        ),
                        Switch(
                          value: widget.settings.whiteBackground,
                          onChanged: _busy
                              ? null
                              : (v) async {
                                  setState(
                                    () => widget.settings.whiteBackground = v,
                                  );
                                  await widget.settings.save();
                                  AppLogger.instance.info(
                                    'ui',
                                    'PNG 白底开关: ${v ? "开" : "关"}',
                                  );
                                },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 4),
                  if (compact)
                    IconButton(
                      tooltip: tr('导出 PNG 到指定位置'),
                      onPressed: _exportPng,
                      icon: const Icon(Icons.download_outlined, size: 18),
                    )
                  else
                    OutlinedButton.icon(
                      onPressed: _exportPng,
                      icon: const Icon(Icons.download_outlined, size: 16),
                      label: Text(tr('导出 PNG')),
                    ),
                  const SizedBox(width: 4),
                  // 一键复制：出图后直接把图片放进剪贴板，粘到微信/文档即可
                  if (compact)
                    IconButton(
                      tooltip: tr('复制当前 PNG 到剪贴板，可直接粘贴到微信 / Word'),
                      onPressed: _pngPath == null ? null : _copyPng,
                      icon: const Icon(Icons.copy_all_outlined, size: 18),
                    )
                  else
                    Tooltip(
                      message: tr('把当前 PNG 复制到剪贴板，可直接粘贴到微信 / Word'),
                      child: OutlinedButton.icon(
                        onPressed: _pngPath == null ? null : _copyPng,
                        icon: const Icon(Icons.copy_all_outlined, size: 16),
                        label: Text(tr('复制 PNG')),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
        // 第二行：当前输出目录 + 更改按钮（让 AI Agent 和用户明确产物位置）
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerLow,
            border: Border(bottom: BorderSide(color: theme.dividerColor)),
          ),
          child: Row(
            children: [
              Icon(Icons.folder_outlined, size: 13, color: theme.hintColor),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  tf('输出目录：{p}', {'p': outputDir}),
                  style: theme.textTheme.bodySmall?.copyWith(fontSize: 11),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Tooltip(
                message: tr('在资源管理器里打开产物所在文件夹'),
                child: TextButton.icon(
                  onPressed: _openArchiveDir,
                  icon: const Icon(Icons.folder_open_outlined, size: 15),
                  label: Text(
                    tr('打开存档目录'),
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
              ),
              TextButton(
                onPressed: _busy ? null : _pickOutputDir,
                child: Text(tr('更改目录'), style: TextStyle(fontSize: 11)),
              ),
            ],
          ),
        ),
        if (_showProgressPanel) _buildRenderProgress(theme),
        Expanded(
          child: _pngPath == null
              ? _emptyHint(
                  theme,
                  _rendering
                      ? tr('正在出图…\n进度见上方，完整日志在下方')
                      : tr('出图后会在这里预览\n点「出图」开始 · 约 15–60 秒'),
                )
              : InteractiveViewer(
                  maxScale: 5,
                  minScale: 0.2,
                  child: Container(
                    alignment: Alignment.center,
                    padding: const EdgeInsets.all(8),
                    child: Image.file(File(_pngPath!), fit: BoxFit.contain),
                  ),
                ),
        ),
        _buildLogPanel(theme),
      ],
    );
  }

  /// 出图进度面板：阶段名 + 百分比 + 耗时 + 实时输出
  Widget _buildRenderProgress(ThemeData theme) {
    final failed = _renderStageName == '失败' || _renderStageName == '异常';
    final color = failed ? Colors.red : theme.colorScheme.primary;
    final pct = (_renderProgress * 100).clamp(0, 100).toStringAsFixed(0);
    final secs = _renderElapsed.inMilliseconds / 1000;

    // 实时输出只取最后几行有信息量的
    final recent = _renderLog
        .where(
          (l) =>
              !l.startsWith('[warning]') &&
              !l.contains('Unable to load glyph range') &&
              !l.startsWith('[pageerror]'),
        )
        .toList();
    final tail =
        recent.length <= 6 ? recent : recent.sublist(recent.length - 6);

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.06),
        border: Border(bottom: BorderSide(color: theme.dividerColor)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                failed ? Icons.error_outline : Icons.sync,
                size: 15,
                color: color,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  _renderStageName,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: failed ? Colors.redAccent : null,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text(
                '$pct%',
                style: TextStyle(
                  fontSize: 13,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: color,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '${secs.toStringAsFixed(1)}s',
                style: TextStyle(
                  fontSize: 12,
                  color: theme.hintColor,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              if (_lastRenderLogPath != null)
                IconButton(
                  tooltip: tr('打开完整日志'),
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 28,
                    minHeight: 24,
                  ),
                  onPressed: () {
                    _appendLog('完整日志：$_lastRenderLogPath');
                    _snack(tf('完整日志：{p}', {'p': _lastRenderLogPath}));
                  },
                  icon: const Icon(Icons.description_outlined, size: 15),
                ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value:
                  _renderProgress <= 0 ? null : _renderProgress.clamp(0.0, 1.0),
              minHeight: 5,
              backgroundColor: theme.dividerColor,
              valueColor: AlwaysStoppedAnimation<Color>(color),
            ),
          ),
          if (tail.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest.withValues(
                  alpha: 0.3,
                ),
                borderRadius: BorderRadius.circular(5),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final l in tail)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 1),
                      child: Text(
                        _shorten(l),
                        style: TextStyle(
                          fontSize: 10.5,
                          fontFamily: 'Consolas',
                          color: theme.hintColor,
                          height: 1.4,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  static String _shorten(String s, {int max = 110}) {
    final t = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    return t.length <= max ? t : '${t.substring(0, max)}…';
  }

  Widget _buildLogPanel(ThemeData theme) {
    return Container(
      height: 130,
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: theme.dividerColor)),
        color: theme.colorScheme.surfaceContainerHighest.withValues(
          alpha: 0.15,
        ),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 6, 2),
            child: Row(
              children: [
                Text(tr('运行日志'), style: theme.textTheme.bodySmall),
                const Spacer(),
                IconButton(
                  tooltip: tr('复制日志'),
                  visualDensity: VisualDensity.compact,
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: _log.join('\n')));
                    _snack(tr('日志已复制'));
                  },
                  icon: const Icon(Icons.copy_all_outlined, size: 15),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              itemCount: _log.length,
              itemBuilder: (_, i) => Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(
                  _log[i],
                  style: TextStyle(
                    fontSize: 11,
                    fontFamily: 'Consolas',
                    color: theme.hintColor,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusBar(ThemeData theme) {
    // SafeArea：手势导航条会盖住 30px 高的状态栏文字
    final model = widget.settings.model.trim();
    final bool modelConnected = isModelApiConnected(
      mode: widget.settings.mode,
      model: model,
      apiKey: widget.settings.apiKey,
    );
    final String modelLabel =
        modelConnected ? tf('模型 {m}', {'m': model}) : tr('未连接模型API');
    final onyx = context.onyx;

    return SafeArea(
      top: false,
      child: Container(
        height: _onyxStyle ? 34 : 30,
        padding: EdgeInsets.symmetric(horizontal: _onyxStyle ? 20 : 14),
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(
              color: _onyxStyle
                  ? onyx.lift.withValues(alpha: 0.55)
                  : theme.dividerColor,
            ),
          ),
          color: _onyxStyle
              ? OnyxColors.page
              : theme.colorScheme.surfaceContainerHighest.withValues(
                  alpha: 0.2,
                ),
        ),
        child: Row(
          children: [
            if (_busy)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: SizedBox(
                  width: 10,
                  height: 10,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.5,
                    color: _onyxStyle ? onyx.ink : null,
                  ),
                ),
              ),
            Expanded(
              child: Text(
                _stage,
                style: _onyxStyle
                    ? onyxText(
                        size: 11,
                        weight: FontWeight.w500,
                        color: onyx.ink3,
                      )
                    : TextStyle(fontSize: 11, color: theme.hintColor),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Text(
              modelLabel,
              style: _onyxStyle
                  ? onyxText(
                      size: 11,
                      weight: FontWeight.w600,
                      color: modelConnected ? onyx.ink2 : onyx.ink3,
                    )
                  : TextStyle(fontSize: 11, color: theme.hintColor),
            ),
          ],
        ),
      ),
    );
  }

  Widget _emptyHint(ThemeData theme, String text) {
    return Center(
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(color: theme.hintColor, height: 1.6),
      ),
    );
  }
}
