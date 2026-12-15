/// 无头海报渲染器入口（CLI / 插件本地出图用）
///
/// 用法：
///   poster_render.exe --in <编制.json> --out <输出.png> [--scale 2] [--hq 名称] [--hidden]
///
/// 设计：
///   - 与界面海报共用同一份 `PosterExportView` / `posterContentSize`；
///   - 不进入主界面、不取单实例锁、不发 API 请求；
///   - 成功后向 stdout 写一行 JSON，然后退出（退出码 0）；失败写 JSON 并以非 0 退出。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'core/orbat.dart';
import 'core/sidc_symbol_assets.dart';
import 'pipeline.dart' show parseTreeJson;
import 'ui/structure_graph.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();

  String? inPath;
  String? outPath;
  String? hq;
  double scale = 2.0;
  for (var i = 0; i < args.length; i++) {
    switch (args[i]) {
      case '--in':
        if (i + 1 < args.length) inPath = args[++i];
        break;
      case '--out':
        if (i + 1 < args.length) outPath = args[++i];
        break;
      case '--hq':
        if (i + 1 < args.length) hq = args[++i];
        break;
      case '--scale':
        if (i + 1 < args.length) {
          scale = double.tryParse(args[++i]) ?? 2.0;
        }
        break;
    }
  }

  if (inPath == null || outPath == null) {
    _fail('缺少参数：需要 --in <json> 与 --out <png>');
    return;
  }
  if (!File(inPath).existsSync()) {
    _fail('输入文件不存在：$inPath');
    return;
  }

  OrbatNode? root;
  try {
    root = parseTreeJson(File(inPath).readAsStringSync());
  } catch (e) {
    _fail('读取/解析 JSON 失败：$e');
    return;
  }
  if (root == null) {
    _fail('JSON 无法解析为编制树');
    return;
  }

  runApp(_PosterShellApp(
    root: root,
    outPath: outPath,
    hqName: hq,
    scale: scale,
  ));
}

void _fail(String message) {
  stdout.writeln(jsonEncode(<String, Object?>{
    'ok': false,
    'error': message,
  }));
  exit(2);
}

class _PosterShellApp extends StatelessWidget {
  final OrbatNode root;
  final String outPath;
  final String? hqName;
  final double scale;

  const _PosterShellApp({
    required this.root,
    required this.outPath,
    this.hqName,
    required this.scale,
  });

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: _PosterShellPage(
        root: root,
        outPath: outPath,
        hqName: hqName,
        scale: scale,
      ),
    );
  }
}

class _PosterShellPage extends StatefulWidget {
  final OrbatNode root;
  final String outPath;
  final String? hqName;
  final double scale;

  const _PosterShellPage({
    required this.root,
    required this.outPath,
    this.hqName,
    required this.scale,
  });

  @override
  State<_PosterShellPage> createState() => _PosterShellPageState();
}

class _PosterShellPageState extends State<_PosterShellPage> {
  final GlobalKey _key = GlobalKey();
  Size _content = Size.zero;
  double _s = 1;
  late final Size _box;

  _PosterShellPageState();

  @override
  void initState() {
    super.initState();
    _content = posterContentSize(widget.root, hqName: widget.hqName);
    const double maxW = 1400;
    const double maxH = 900;
    _s = math.min(1.0, math.min(maxW / _content.width, maxH / _content.height));
    _box = Size(_content.width * _s, _content.height * _s);
    WidgetsBinding.instance.addPostFrameCallback((_) => _capture());
  }

  Future<void> _capture() async {
    final Stopwatch sw = Stopwatch()..start();
    try {
      // 预热军标，避免截图时图片还没解码。
      for (final String asset in kBattleOrderSymbolAssets.values) {
        await precacheImage(AssetImage(asset), context);
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
      await WidgetsBinding.instance.endOfFrame;

      final RenderRepaintBoundary? boundary =
          _key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) {
        _fail('布局未完成：找不到 RepaintBoundary');
        return;
      }
      final Size sz = boundary.size;
      // 与界面一致：目标 2× 自然尺寸；大图按约 40MP 上限回退。
      double ratio = widget.scale / _s;
      ratio =
          math.min(ratio, math.sqrt(40e6 / math.max(1, sz.width * sz.height)));
      ratio = ratio.clamp(1.0, 6.0);
      final ui.Image image = await boundary.toImage(pixelRatio: ratio);
      final ByteData? data =
          await image.toByteData(format: ui.ImageByteFormat.png);
      final int w = (sz.width * ratio).round();
      final int h = (sz.height * ratio).round();
      image.dispose();
      if (data == null) {
        _fail('PNG 编码为空');
        return;
      }
      final File out = File(widget.outPath);
      await out.parent.create(recursive: true);
      await out.writeAsBytes(data.buffer.asUint8List(), flush: true);
      stdout.writeln(jsonEncode(<String, Object?>{
        'ok': true,
        'renderer': 'poster',
        'png': out.path,
        'width': w,
        'height': h,
        'elapsedMs': sw.elapsedMilliseconds,
      }));
      exit(0);
    } catch (e) {
      _fail('渲染失败：$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    // 用 Stack + Positioned（不给宽高）拿到无界约束，避免被窗口尺寸裁切；
    // 与界面里 OverlayEntry 的摆放方式一致。
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Material(
        color: Colors.white,
        child: Stack(
          children: <Widget>[
            Positioned(
              left: 0,
              top: 0,
              child: RepaintBoundary(
                key: _key,
                child: SizedBox(
                  width: _box.width,
                  height: _box.height,
                  child: FittedBox(
                    fit: BoxFit.contain,
                    alignment: Alignment.topLeft,
                    child: SizedBox(
                      width: _content.width,
                      height: _content.height,
                      child: Material(
                        color: Colors.white,
                        child: PosterExportView(
                          root: widget.root,
                          hqName: widget.hqName,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
