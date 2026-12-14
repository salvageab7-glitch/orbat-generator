/// 本机环境自检
///
/// 只查本地，不发任何 API 请求（不消耗额度）。
/// 目的是回答一个问题：**这台机器现在能不能完整跑完「识图 → 出图」全流程**。
library;

import 'dart:convert';
import 'dart:io';

import '../i18n/l10n.dart';
import 'logger.dart';

class CheckItem {
  final String name;
  final bool ok;
  final bool optional;
  final String detail;
  final String? fix;

  CheckItem({
    required this.name,
    required this.ok,
    required this.detail,
    this.optional = false,
    this.fix,
  });

  String get level => ok ? 'ok' : (optional ? 'warn' : 'fail');
}

class SelfCheckResult {
  final List<CheckItem> items;

  const SelfCheckResult(this.items);

  bool get allOk => items.where((i) => !i.optional).every((i) => i.ok);
  int get failCount => items.where((i) => !i.ok && !i.optional).length;
  int get warnCount => items.where((i) => !i.ok && i.optional).length;
}

/// One step of a running self-check, for a determinate progress ring.
class SelfCheckProgress {
  final int completed;
  final int total;
  final String label;

  const SelfCheckProgress({
    required this.completed,
    required this.total,
    required this.label,
  });

  double get value =>
      total <= 0 ? 0 : (completed / total).clamp(0.0, 1.0).toDouble();
}

class SelfCheck {
  /// [renderScriptPath] 用户在设置里配置的渲染脚本路径
  /// [apiKey] 当前的 API Key（只判断是否为空，不发请求）
  ///
  /// [localFirst] 为 true 时跑「本地优先」自检：只恢复主路径（本地海报）需要的项，
  /// 不查 Node/浏览器/渲染脚本/渲染站点（那些归 [runOnlineCompat]）。
  /// [assetsCheck] / [layoutCheck] / [localSmoke] 由界面层注入（需要 Flutter 资源/渲染能力）。
  static Future<SelfCheckResult> run({
    String? renderScriptPath,
    String? apiKey,
    String? apiBaseUrl,
    bool smokeRender = false,
    String? outputDir,
    int? mode,
    Future<CheckItem> Function()? androidSmoke,
    void Function(SelfCheckProgress progress)? onProgress,
    bool localFirst = false,
    Future<CheckItem> Function()? assetsCheck,
    Future<CheckItem> Function()? layoutCheck,
    Future<CheckItem> Function()? localSmoke,
  }) async {
    final items = <CheckItem>[];
    final int total = smokeRender ? 10 : 9;
    void report(String label) => onProgress?.call(SelfCheckProgress(
          completed: items.length,
          total: total,
          label: label,
        ));
    report(tr('准备'));
    final log = AppLogger.instance;
    log.section('环境自检');
    if (localFirst) {
      return _runLocalFirst(
        apiKey: apiKey,
        apiBaseUrl: apiBaseUrl,
        smokeRender: smokeRender,
        outputDir: outputDir,
        mode: mode,
        assetsCheck: assetsCheck,
        layoutCheck: layoutCheck,
        localSmoke: localSmoke,
        onProgress: onProgress,
      );
    }
    // 安卓端：出图走内置 WebView 线上渲染，Node/浏览器/渲染脚本三项均不适用
    final isAndroid = Platform.isAndroid;
    String? nodePath; // Windows 分支填充，冒烟用
    String? script; // Windows 分支填充，冒烟用

    // ---------- 1. Node.js ----------
    if (isAndroid) {
      items.add(CheckItem(
        name: tr('Node.js'),
        ok: true,
        detail: tr('安卓端不需要（出图走内置 WebView）'),
      ));
    } else {
      nodePath = _findNode();
      if (nodePath != null) {
        try {
          final r = await Process.run(nodePath, ['-v']);
          final ver = r.stdout.toString().trim();
          final major =
              int.tryParse(ver.replaceAll('v', '').split('.').first) ?? 0;
          items.add(CheckItem(
            name: tr('Node.js'),
            ok: major >= 24,
            detail: '$ver  ($nodePath)',
            fix: major >= 24 ? null : '出图脚本要求 Node.js ≥ 24（低版本会静默挂死），当前 $ver',
          ));
        } catch (e) {
          items.add(CheckItem(
            name: tr('Node.js'),
            ok: false,
            detail: '无法执行: $e',
            fix: tr('检查 Node.js 安装是否完整'),
          ));
        }
      } else {
        items.add(CheckItem(
          name: tr('Node.js'),
          ok: false,
          detail: tr('未找到'),
          fix: tr('安装 Node.js 24 或更高版本（出图依赖它）'),
        ));
      }
    }

    report(tr('检查浏览器'));
    // ---------- 2. 浏览器 ----------
    if (isAndroid) {
      items.add(CheckItem(
        name: tr('浏览器（出图用）'),
        ok: true,
        detail: tr('安卓端使用内置 WebView'),
      ));
    } else {
      final browsers = _findBrowsers();
      items.add(CheckItem(
        name: tr('浏览器（出图用）'),
        ok: browsers.isNotEmpty,
        detail: browsers.isEmpty ? '未找到 Chrome / Edge' : browsers.join('、'),
        fix: browsers.isEmpty ? '出图需要 Chrome 或 Edge，请安装其一' : null,
      ));
    }

    report(tr('检查渲染脚本'));
    // ---------- 3. 渲染脚本 ----------
    if (isAndroid) {
      items.add(CheckItem(
        name: tr('渲染脚本'),
        ok: true,
        detail: tr('安卓端不需要（出图走内置 WebView）'),
      ));
    } else {
      script = renderScriptPath?.trim();
      if (script == null || script.isEmpty) {
        // 没配置时，看 exe 同级 runtime 里有没有
        final bundled = _bundledScript();
        items.add(CheckItem(
          name: tr('渲染脚本'),
          ok: bundled != null,
          detail: bundled != null ? '使用内置: $bundled' : '设置里未指定，且未找到内置脚本',
          fix: bundled != null ? null : '在设置中指定 render_orbat.js 的路径',
        ));
      } else {
        final f = File(script);
        items.add(CheckItem(
          name: tr('渲染脚本'),
          ok: f.existsSync(),
          detail: script,
          fix: f.existsSync() ? null : '该路径下找不到文件，请重新指定',
        ));
      }
    }

    report(tr('检查 API Key'));
    // ---------- 4. API Key ----------
    // 模式三（Agent 全权）不需要软件 API：列为可选提示而非失败项
    final key = apiKey?.trim() ?? '';
    final keyOptional = mode == 2 || isAndroid && mode == null;
    items.add(CheckItem(
      name: tr('API Key'),
      ok: key.isNotEmpty,
      optional: keyOptional,
      detail: key.isEmpty
          ? (keyOptional ? '未配置（当前模式不需要）' : '未配置')
          : AppLogger.keyFingerprint(key),
      fix: key.isEmpty && !keyOptional ? '在设置里填入 API Key' : null,
    ));

    report(tr('检查工作目录'));
    // ---------- 5. 目录可写 ----------
    final logDir = log.logDirPath;
    final snapDir = log.snapshotDirPath;
    final writable = logDir != null && snapDir != null;
    items.add(CheckItem(
      name: tr('工作目录'),
      ok: writable,
      detail: writable ? tr('日志/快照目录可写') : tr('日志系统未初始化'),
      fix: writable ? null : '检查磁盘权限，或以管理员身份运行一次',
    ));

    report(tr('检查运行环境'));
    items.add(checkRuntimeEnvironment(isAndroid: isAndroid));

    report(tr('检查输出目录'));
    // ---------- 6. 输出目录（编制档案） ----------
    // Windows：检查"当前工作目录是否可写"（输出路径由用户在出图时选择）
    // 安卓：Directory.current 是 / 永远不可写，改查实际使用的输出归档目录
    if (isAndroid) {
      final target = (outputDir ?? '').trim().isEmpty
          ? Directory.systemTemp.path
          : outputDir!.trim();
      var outOk = true;
      var outDetail = target;
      try {
        final d = Directory(target);
        if (!d.existsSync()) d.createSync(recursive: true);
        final probe = File('${d.path}${Platform.pathSeparator}.write_probe');
        probe.writeAsStringSync('ok');
        probe.deleteSync();
        outDetail = tr('产物输出目录可写');
      } catch (_) {
        outOk = false;
        outDetail = '$target（不可写）';
      }
      items.add(CheckItem(
        name: tr('输出目录可写'),
        ok: outOk,
        detail: outDetail,
        fix: outOk ? null : '在设置里更换输出目录，或清理存储空间后重试',
      ));
    } else {
      var cwdOk = true;
      String cwdDetail = Directory.current.path;
      try {
        final probe = File(
            '${Directory.current.path}${Platform.pathSeparator}.write_probe');
        probe.writeAsStringSync('ok');
        probe.deleteSync();
      } catch (_) {
        cwdOk = false;
        cwdDetail = '${Directory.current.path}（不可写）';
      }
      items.add(CheckItem(
        name: tr('当前目录可写'),
        ok: cwdOk,
        detail: cwdDetail,
        fix: cwdOk ? null : '出图会写到这里，请换一个有写权限的位置',
      ));
    }

    report(tr('检查网络'));
    // ---------- 7. 网络（可选，不算失败） ----------
    final Uri? apiUri = Uri.tryParse((apiBaseUrl ?? '').trim());
    final String apiHost =
        (apiUri?.host.isNotEmpty ?? false) ? apiUri!.host : 'api.deepseek.com';
    final int apiPort = apiUri?.hasPort == true
        ? apiUri!.port
        : (apiUri?.scheme == 'http' ? 80 : 443);
    final dsOk = await _tcpReachable(apiHost, apiPort);
    items.add(CheckItem(
      name: tr('AI 接口连通'),
      ok: dsOk,
      optional: true,
      detail: dsOk ? '$apiHost:$apiPort 可达' : '连接超时或被拦截',
      fix: dsOk ? null : '识图需要联网访问 $apiHost',
    ));

    report(tr('检查渲染站点'));
    final saOk = await _tcpReachable('spatialillusions.com', 443);
    items.add(CheckItem(
      name: tr('渲染站点连通'),
      ok: saOk,
      optional: true,
      detail: saOk ? 'spatialillusions.com:443 可达' : '连接超时或被拦截',
      fix: saOk ? null : '出图需要联网访问 spatialillusions.com',
    ));

    // ---------- 8. 出图冒烟（可选，真跑一次 3 节点渲染） ----------
    // 前面几项全是"存在性检查"：浏览器装了、域名通、脚本在。
    // 但站点改版、浏览器被策略禁用、node 版本不兼容，都会让这些检查全绿却出不了图。
    // 这一项用内置的 3 节点固定 JSON 真渲染一次，把"能不能出图"变成确定性结论。
    if (smokeRender) {
      report(tr('出图冒烟（真渲染一次）'));
      items.add(await _smokeRender(
          nodePath: isAndroid ? null : nodePath,
          script: isAndroid ? null : (script ?? _bundledScript()),
          androidSmoke: androidSmoke));
      report(tr('完成'));
    } else {
      report(tr('完成'));
    }

    for (final i in items) {
      log.info('selfcheck',
          '${i.level.toUpperCase()} ${i.name}: ${i.detail}${i.fix != null ? " | 建议: ${i.fix}" : ""}');
    }

    return SelfCheckResult(items);
  }

  // ---------- 本地优先自检（桌面/安卓界面默认） ----------

  static Future<SelfCheckResult> _runLocalFirst({
    String? apiKey,
    String? apiBaseUrl,
    bool smokeRender = false,
    String? outputDir,
    int? mode,
    Future<CheckItem> Function()? assetsCheck,
    Future<CheckItem> Function()? layoutCheck,
    Future<CheckItem> Function()? localSmoke,
    void Function(SelfCheckProgress progress)? onProgress,
  }) async {
    final items = <CheckItem>[];
    final isAndroid = Platform.isAndroid;
    final bool doSmoke = smokeRender && localSmoke != null;
    final int total = 5 +
        (assetsCheck != null ? 1 : 0) +
        (layoutCheck != null ? 1 : 0) +
        (doSmoke ? 1 : 0);
    void report(String label) => onProgress?.call(SelfCheckProgress(
          completed: items.length,
          total: total,
          label: label,
        ));
    final log = AppLogger.instance;

    report(tr('检查 API Key'));
    final key = apiKey?.trim() ?? '';
    final keyOptional = mode == 2 || isAndroid && mode == null;
    items.add(CheckItem(
      name: tr('API Key'),
      ok: key.isNotEmpty,
      optional: keyOptional,
      detail: key.isEmpty
          ? (keyOptional ? '未配置（当前模式不需要）' : '未配置')
          : AppLogger.keyFingerprint(key),
      fix: key.isEmpty && !keyOptional ? '在设置里填入 API Key' : null,
    ));

    report(tr('检查工作目录'));
    final writable =
        log.logDirPath != null && log.snapshotDirPath != null;
    items.add(CheckItem(
      name: tr('工作目录'),
      ok: writable,
      detail: writable ? tr('日志/快照目录可写') : tr('日志系统未初始化'),
      fix: writable ? null : '检查磁盘权限，或以管理员身份运行一次',
    ));

    report(tr('检查运行环境'));
    items.add(checkRuntimeEnvironment(isAndroid: isAndroid));

    report(tr('检查输出目录'));
    if (isAndroid) {
      final target = (outputDir ?? '').trim().isEmpty
          ? Directory.systemTemp.path
          : outputDir!.trim();
      var outOk = true;
      var outDetail = target;
      try {
        final d = Directory(target);
        if (!d.existsSync()) d.createSync(recursive: true);
        final probe = File('${d.path}${Platform.pathSeparator}.write_probe');
        probe.writeAsStringSync('ok');
        probe.deleteSync();
        outDetail = tr('产物输出目录可写');
      } catch (_) {
        outOk = false;
        outDetail = '$target（不可写）';
      }
      items.add(CheckItem(
        name: tr('输出目录可写'),
        ok: outOk,
        detail: outDetail,
        fix: outOk ? null : '在设置里更换输出目录，或清理存储空间后重试',
      ));
    } else {
      var cwdOk = true;
      String cwdDetail = Directory.current.path;
      try {
        final probe = File(
            '${Directory.current.path}${Platform.pathSeparator}.write_probe');
        probe.writeAsStringSync('ok');
        probe.deleteSync();
      } catch (_) {
        cwdOk = false;
        cwdDetail = '${Directory.current.path}（不可写）';
      }
      items.add(CheckItem(
        name: tr('当前目录可写'),
        ok: cwdOk,
        detail: cwdDetail,
        fix: cwdOk ? null : '出图会写到这里，请换一个有写权限的位置',
      ));
    }

    report(tr('检查网络'));
    final Uri? apiUri = Uri.tryParse((apiBaseUrl ?? '').trim());
    final String apiHost =
        (apiUri?.host.isNotEmpty ?? false) ? apiUri!.host : 'api.deepseek.com';
    final int apiPort = apiUri?.hasPort == true
        ? apiUri!.port
        : (apiUri?.scheme == 'http' ? 80 : 443);
    final dsOk = await _tcpReachable(apiHost, apiPort);
    items.add(CheckItem(
      name: tr('AI 接口连通'),
      ok: dsOk,
      optional: true,
      detail: dsOk ? '$apiHost:$apiPort 可达' : '连接超时或被拦截',
      fix: dsOk ? null : '识图需要联网访问 $apiHost',
    ));

    if (assetsCheck != null) {
      report(tr('检查军标素材'));
      items.add(await assetsCheck());
    }
    if (layoutCheck != null) {
      report(tr('检查海报布局'));
      items.add(await layoutCheck());
    }
    if (doSmoke) {
      report(tr('本地出图冒烟'));
      items.add(await localSmoke());
    }
    report(tr('完成'));

    for (final i in items) {
      log.info(
          'selfcheck',
          '${i.level.toUpperCase()} ${i.name}: ${i.detail}${i.fix != null ? " | 建议: ${i.fix}" : ""}');
    }
    return SelfCheckResult(items);
  }

  /// 「线上兼容环境检查」：仅检查线上 spatialillusions 出图所需依赖，
  /// 与本地主路径无关，也不影响自检结论；在「⋯」菜单里单独触发。
  static Future<SelfCheckResult> runOnlineCompat({
    String? renderScriptPath,
    void Function(SelfCheckProgress progress)? onProgress,
  }) async {
    final items = <CheckItem>[];
    const int total = 4;
    void report(String label) => onProgress?.call(SelfCheckProgress(
          completed: items.length,
          total: total,
          label: label,
        ));
    final log = AppLogger.instance;
    log.section('线上兼容环境检查');

    report(tr('检查 Node.js'));
    final nodePath = _findNode();
    if (nodePath == null) {
      items.add(CheckItem(
        name: tr('Node.js'),
        ok: false,
        detail: tr('未找到'),
        fix: tr('安装 Node.js 24 或更高版本（仅线上兼容出图需要）'),
      ));
    } else {
      try {
        final r = await Process.run(nodePath, ['-v']);
        final ver = r.stdout.toString().trim();
        final major =
            int.tryParse(ver.replaceAll('v', '').split('.').first) ?? 0;
        items.add(CheckItem(
          name: tr('Node.js'),
          ok: major >= 24,
          detail: '$ver  ($nodePath)',
          fix: major >= 24
              ? null
              : '线上兼容出图要求 Node.js ≥ 24，当前 $ver',
        ));
      } catch (e) {
        items.add(CheckItem(
          name: tr('Node.js'),
          ok: false,
          detail: '无法执行: $e',
          fix: tr('检查 Node.js 安装是否完整'),
        ));
      }
    }

    report(tr('检查浏览器'));
    final browsers = _findBrowsers();
    items.add(CheckItem(
      name: tr('浏览器（出图用）'),
      ok: browsers.isNotEmpty,
      detail: browsers.isEmpty ? '未找到 Chrome / Edge' : browsers.join('、'),
      fix: browsers.isEmpty ? '线上兼容出图需要 Chrome 或 Edge，请安装其一' : null,
    ));

    report(tr('检查渲染脚本'));
    final script = renderScriptPath?.trim();
    if (script == null || script.isEmpty) {
      final bundled = _bundledScript();
      items.add(CheckItem(
        name: tr('渲染脚本'),
        ok: bundled != null,
        detail: bundled != null ? '使用内置: $bundled' : '设置里未指定，且未找到内置脚本',
        fix: bundled != null ? null : '在设置中指定 render_orbat.js 的路径',
      ));
    } else {
      final f = File(script);
      items.add(CheckItem(
        name: tr('渲染脚本'),
        ok: f.existsSync(),
        detail: script,
        fix: f.existsSync() ? null : '该路径下找不到文件，请重新指定',
      ));
    }

    report(tr('检查渲染站点'));
    final saOk = await _tcpReachable('spatialillusions.com', 443);
    items.add(CheckItem(
      name: tr('渲染站点连通'),
      ok: saOk,
      optional: true,
      detail: saOk ? 'spatialillusions.com:443 可达' : '连接超时或被拦截',
      fix: saOk ? null : '线上兼容出图需要联网访问 spatialillusions.com',
    ));
    report(tr('完成'));

    for (final i in items) {
      log.info(
          'selfcheck',
          '${i.level.toUpperCase()} ${i.name}: ${i.detail}${i.fix != null ? " | 建议: ${i.fix}" : ""}');
    }
    return SelfCheckResult(items);
  }

  // ---------- 工具 ----------

  /// 运行环境检查：配置目录 / 临时目录是否可写。
  ///
  /// 低完整性进程（被沙箱、安全软件或受限令牌启动）会出现：
  ///   · %APPDATA% 写不进去 → 设置永远保存不了、每次启动都重新自检；
  ///   · %TEMP% 写不进去 → Chrome 的沙箱初始化失败并直接崩溃（0x80000003）；
  /// 这时只报"渲染脚本报错"会把人带偏，所以单独列一项并给出修复命令。
  static CheckItem checkRuntimeEnvironment({
    bool isAndroid = false,
    String? appDataPath,
    String? tempPath,
    String? exeDir,
  }) {
    final name = tr('运行环境');
    if (isAndroid) {
      return CheckItem(
        name: name,
        ok: true,
        detail: tr('安卓端由系统权限管理'),
      );
    }

    final appData = appDataPath ?? Platform.environment['APPDATA'];
    final temp = tempPath ?? Directory.systemTemp.path;
    final checks = <MapEntry<String, bool>>[
      if (appData != null && appData.trim().isNotEmpty)
        MapEntry(tr('配置目录'), _dirWritable('$appData/OrbatGenerator')),
      MapEntry(tr('临时目录'), _dirWritable(temp)),
    ];
    final bad = checks.where((e) => !e.value).map((e) => e.key).toList();
    final ok = bad.isEmpty;
    final separator = L10n.isEn ? ', ' : '、';
    final dir = exeDir ?? File(Platform.resolvedExecutable).parent.path;
    return CheckItem(
      name: name,
      ok: ok,
      detail: ok
          ? tr('配置目录、临时目录可写')
          : '${bad.join(separator)} ${tr('不可写（可能是沙箱或低完整性运行）')}',
      fix: ok
          ? null
          : '${tr('请从普通桌面启动，并检查安全软件/沙箱限制')}。'
              'icacls "$dir" /setintegritylevel (OI)(CI)Medium /T',
    );
  }

  static bool _dirWritable(String path) {
    try {
      final dir = Directory(path);
      if (!dir.existsSync()) dir.createSync(recursive: true);
      final probe =
          File('${dir.path}${Platform.pathSeparator}.write_probe_$pid');
      probe.writeAsStringSync('ok');
      probe.deleteSync();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// 微型出图冒烟：3 个节点的固定 JSON → 调渲染脚本 → 检查 PNG 真的产出了。
  ///
  /// 只用本地脚本与线上站点，不消耗任何 API 额度。
  /// 失败原因分三类写进 detail，用户一看就知道该修哪里：
  ///   脚本/Node 环境 → 出图脚本本身跑不起来
  ///   站点未就绪     → 网络到不了或站点改版
  ///   产物为空       → 渲染没报错但没画出东西（最隐蔽的一种）
  static Future<CheckItem> _smokeRender({
    required String? nodePath,
    required String? script,
    Future<CheckItem> Function()? androidSmoke,
  }) async {
    final name = tr('出图冒烟（真渲染一次）');
    // 安卓端：由 UI 层用内置样例 JSON + 隐藏 WebView 执行，自检本身不持有 UI。
    if (Platform.isAndroid) {
      if (androidSmoke != null) return androidSmoke();
      return CheckItem(
        name: name,
        ok: true,
        detail: tr('安卓端跳过（出图在首次使用时验证）'),
        optional: true,
      );
    }
    if (nodePath == null) {
      return CheckItem(
        name: name,
        ok: false,
        detail: tr('跳过：没找到 Node.js'),
        fix: tr('先解决 Node.js，再跑自检'),
        optional: true,
      );
    }
    if (script == null || !File(script).existsSync()) {
      return CheckItem(
        name: name,
        ok: false,
        detail: tr('跳过：找不到 render_orbat.js'),
        fix: tr('在设置里指定渲染脚本路径'),
        optional: true,
      );
    }

    Directory? tmp;
    final sw = Stopwatch()..start();
    try {
      tmp = _makeWorkDir();
      final jsonPath = '${tmp.path}${Platform.pathSeparator}smoke.json';
      final outBase = '${tmp.path}${Platform.pathSeparator}smoke_out';
      // 3 节点固定用例：师部 + 机步营 + 炮兵连，覆盖陆地符号与修饰位。
      // 必须带齐渲染器要求的 7 个 options 键——站点导入器缺键会静默不画
      // （实测漏 dashed/showMapLabels 时，SVG 画布一直空到超时）。
      Map<String, dynamic> node(String name, String sidc,
              [List<Map<String, dynamic>> kids = const []]) =>
          {
            'options': {
              'sidc': sidc,
              'uniqueDesignation': name,
              'additionalInformation': '',
              'dashed': false,
              'outline': false,
              'plain-text-mode': false,
              'showMapLabels': true,
            },
            'subOrganizations': kids,
          };
      // 名称必须短：站点对长标签会换行/截断，而渲染脚本靠"SVG 里出现根名"
      // 判断导入成功——长名会让这个判定永远失败（实测 'Smoke Test Division' 必挂，
      // 换成 'Smoke Div' 立刻通过）。生产侧靠 _adaptNameForRenderer 压长度兜底。
      final smokeMap = node('Smoke Div', '130310002111000000000000000000', [
        node('1st Bn', '130310001612110000000000000000'),
        node('Arty Coy', '130310001513030000000000000000'),
      ]);
      smokeMap['commandLevels'] = '3';
      final smokeJson = const JsonEncoder.withIndent('  ').convert(smokeMap);
      File(jsonPath).writeAsStringSync(smokeJson);

      final r = await Process.run(
        nodePath,
        [script, jsonPath, outBase],
        environment: {
          'ORBAT_WORK_DIR': tmp.path,
          'SCALE': '1',
          'RENDER_PORT': '9426',
        },
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      ).timeout(const Duration(seconds: 150));

      final png = File('$outBase.png');
      final ms = sw.elapsedMilliseconds;
      if (r.exitCode != 0 || !png.existsSync()) {
        final tail = '${r.stdout}\n${r.stderr}'.trim();
        final hint = tail.contains('站点初始化')
            ? '渲染站点未就绪（网络或站点改版）'
            : (tail.contains('FATAL') ? '出图脚本环境不满足（Node 版本等）' : '渲染脚本报错');
        return CheckItem(
          name: name,
          ok: false,
          detail: '失败（${ms}ms）：$hint',
          fix: '详情见日志 selfcheck/smoke 段：${_tail(tail, 300)}',
        );
      }
      final size = png.lengthSync();
      if (size < 1000) {
        return CheckItem(
          name: name,
          ok: false,
          detail: tf('产物过小（{n}B），渲染可能没画出内容', {'n': size}),
          fix: tr('先用界面上的「出图」手动试一张，再看日志'),
        );
      }
      return CheckItem(
        name: name,
        ok: true,
        detail: tf('{ms}ms 出图成功，PNG {kb}KB',
            {'ms': ms, 'kb': (size / 1024).toStringAsFixed(0)}),
      );
    } catch (e) {
      return CheckItem(
        name: name,
        ok: false,
        detail: '异常：$e',
        fix: tr('检查网络与 Node 环境；命令行手动跑 render_orbat.js 可看到完整报错'),
      );
    } finally {
      AppLogger.instance
          .info('selfcheck', 'smoke: ${sw.elapsedMilliseconds}ms');
      if (tmp != null) {
        // Profile 可能还被 Chrome 子进程短暂占用，重试几次；最坏留到下次启动清理。
        for (var i = 0; i < 3; i++) {
          try {
            if (tmp.existsSync()) tmp.deleteSync(recursive: true);
            break;
          } catch (_) {
            await Future<void>.delayed(const Duration(milliseconds: 200));
          }
        }
      }
    }
  }

  /// 找一个**确实可写**的临时目录，并为本次自检创建唯一子目录。
  ///
  /// 不能直接用 systemTemp：本机（以及部分企业的受控环境）对新 exe 限制写外部目录，
  /// 会报 errno 5；安装版装进 Program Files 时同理。所以按
  /// 系统临时 → 当前目录 → exe 同级 tmp 依次试写，全失败才抛错。
  ///
  /// 目录名带 pid + 时间戳：旧版所有实例共用 `orbat_smoke/`，两个自检同时跑时
  /// 会互相删掉对方的 profile / DevToolsActivePort，表现为 40 秒等待后失败。
  static Directory _makeWorkDir() {
    final tag = '${pid}_${DateTime.now().millisecondsSinceEpoch}';
    final candidates = <String>[
      Directory.systemTemp.path,
      Directory.current.path,
      '${File(Platform.resolvedExecutable).parent.path}${Platform.pathSeparator}tmp',
    ];
    final errors = <String>[];
    for (final base in candidates) {
      try {
        _cleanupStaleSmokeDirs(base);
        final d = Directory('$base${Platform.pathSeparator}orbat_smoke_$tag');
        d.createSync(recursive: true);
        final probe = File('${d.path}${Platform.pathSeparator}.probe');
        probe.writeAsStringSync('ok');
        probe.deleteSync();
        AppLogger.instance.info('selfcheck', 'smoke workdir: ${d.path}');
        return d;
      } catch (e) {
        errors.add('$base: $e');
      }
    }
    throw FileSystemException(
        '找不到可写的临时目录（系统临时/当前目录/exe同级均不可写）: ${errors.join('; ')}');
  }

  /// 清掉 6 小时前的自检残留目录（失败的 Chrome profile 最多 15MB）。
  static void _cleanupStaleSmokeDirs(String base) {
    try {
      final cutoff = DateTime.now().subtract(const Duration(hours: 6));
      for (final e in Directory(base).listSync()) {
        if (e is! Directory) continue;
        final name = e.path.split(Platform.pathSeparator).last;
        if (name != 'orbat_smoke' && !name.startsWith('orbat_smoke_')) {
          continue;
        }
        try {
          if (e.statSync().modified.isBefore(cutoff)) {
            e.deleteSync(recursive: true);
          }
        } catch (_) {}
      }
    } catch (_) {}
  }

  static String _tail(String s, int max) {
    final t = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    return t.length <= max ? t : '…${t.substring(t.length - max)}';
  }

  static String? _findNode() {
    const candidates = [
      r'C:\Program Files\nodejs\node.exe',
      r'C:\Program Files (x86)\nodejs\node.exe',
    ];
    for (final c in candidates) {
      if (File(c).existsSync()) return c;
    }
    // PATH 里找
    try {
      final r = Process.runSync('where', ['node']);
      if (r.exitCode == 0) {
        final first = r.stdout.toString().trim().split('\n').first.trim();
        if (first.isNotEmpty && File(first).existsSync()) return first;
      }
    } catch (_) {}
    return null;
  }

  static List<String> _findBrowsers() {
    const candidates = [
      r'C:\Program Files\Google\Chrome\Application\chrome.exe',
      r'C:\Program Files (x86)\Google\Chrome\Application\chrome.exe',
      r'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe',
      r'C:\Program Files\Microsoft\Edge\Application\msedge.exe',
    ];
    final out = <String>[];
    for (final c in candidates) {
      if (File(c).existsSync()) {
        out.add(c.contains('chrome') ? 'Chrome' : 'Edge');
      }
    }
    return out.toSet().toList();
  }

  static String? _bundledScript() {
    try {
      final exeDir = File(Platform.resolvedExecutable).parent;
      final p = '${exeDir.path}${Platform.pathSeparator}runtime'
          '${Platform.pathSeparator}render_orbat.js';
      if (File(p).existsSync()) return p;
      // 开发环境：从项目目录找
      final dev = '${Directory.current.path}${Platform.pathSeparator}runtime'
          '${Platform.pathSeparator}render_orbat.js';
      if (File(dev).existsSync()) return dev;
    } catch (_) {}
    return null;
  }

  static Future<bool> _tcpReachable(String host, int port,
      {Duration timeout = const Duration(seconds: 3)}) async {
    try {
      final socket = await Socket.connect(host, port, timeout: timeout);
      socket.destroy();
      return true;
    } catch (_) {
      return false;
    }
  }
}
