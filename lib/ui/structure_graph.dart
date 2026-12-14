import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../core/orbat.dart';
import '../core/sidc.dart';
import '../core/sidc_symbol_assets.dart';
import '../core/tree_edit.dart';
import '../i18n/l10n.dart';
import 'theme/onyx_tokens.dart';

/// 结构树图（011）：自绘画布 + 自研「横/纵」两级布局。
///
/// 布局规则（012 P3）：
/// * 主节点在最上方；
/// * 第一级横向排开，主节点下引竖线→横杠→短竖线接入；
/// * 第二级纵向堆叠在第一级节点的**右侧**：从父节点底边中点引一条竖线，
///   每个子节点各用一条横线从竖线接到自己的左边中点；
/// * 更深层沿用纵向规则（先服务“主节点-第一级-第二级”三档视图）。
class StructureGraphView extends StatefulWidget {
  final OrbatNode root;
  final ValidationReport? report;
  final String? selectedPath;
  final bool canEdit;
  final int revision;
  final void Function(OrbatNode node, String path)? onSelect;
  final void Function(OrbatNode node, OrbatNode target, DropMode mode)? onMove;
  final void Function(OrbatNode node)? onMoveDialog;

  /// 双击卡片：编辑名称 / 备注 / 规模 / 图标。
  final void Function(OrbatNode node, String path)? onEdit;

  /// 右键卡片：弹出增删菜单（位置为全局坐标）。
  final void Function(OrbatNode node, String path, Offset globalPosition)?
      onContextMenu;

  /// 需要展开的节点路径（新增下级后由外部传入）。
  final String? revealPath;

  /// 手动指定的一级 HQ 单位名称（null = 没有 HQ，全部平级并排）。
  final String? hqName;

  const StructureGraphView({
    super.key,
    required this.root,
    this.report,
    this.selectedPath,
    this.canEdit = false,
    this.revision = 0,
    this.onSelect,
    this.onMove,
    this.onMoveDialog,
    this.onEdit,
    this.onContextMenu,
    this.revealPath,
    this.hqName,
  });

  @override
  State<StructureGraphView> createState() => _StructureGraphViewState();
}

// ---- 海报风（Battle Order 样张）尺寸 ----
/// 军标框
const double _boxW = 92;
const double _boxH = 64;

/// 框上方梯队符号的高度
const double _glyphH = 20;

/// 框右侧文字列宽度
const double _textW = 150;

/// 普通节点（框 + 文字）与标题横幅
const double _cardW = _boxW + 12 + _textW; // 254
const double _cardH = _boxH + _glyphH; // 74
const double _rootW = 430;
const double _rootH = 96;

const double _pad = 64;

/// 结构页固定浅灰纸面（不随软件外观变化）
const Color _paperBg = Color(0xFFEFEFEC);

/// 画布底部给图例/页脚预留的高度
const double _legendReserve = 215;

/// 主节点 → 第一级的垂直间距
const double _rootGap = 52;

/// 第一级节点之间的水平间距
const double _siblingGap = 30;

/// 竖线到子节点左边缘的水平间距（横线长度）
const double _colGap = 22;

/// 父节点底边到第一个子节点顶边的垂直间距
const double _childGap = 26;

/// 纵向堆叠时子节点之间的垂直间距
const double _vGap = 18;

/// 副主官（HQ）紧贴父节点的偏移
const double _hqOffsetX = 14;
const double _hqGap = 16;

/// HQ 横杠到下级行顶边的间距
const double _hqBusGap = 26;

/// 一级 HQ 的下标：只有主节点（根）才有 HQ 位，由用户在下拉列表里指定。
int _hqIndexIn(OrbatNode parent, String? hqName, int depth) {
  if (depth != 0 || hqName == null || hqName.isEmpty) return -1;
  return parent.children
      .indexWhere((c) => c.uniqueDesignation.trim() == hqName.trim());
}

/// SIDC 第 8-9 位的梯队符号（BO 样张写法）。
String _echelonGlyph(String sidc) {
  if (sidc.length != 30) return '';
  return switch (sidc.substring(8, 10)) {
    '11' => 'Ø',
    '12' => '•',
    '13' => '••',
    '14' => '•••',
    '15' => 'I',
    '16' => 'II',
    '17' => 'III',
    '18' => 'X',
    '21' => 'XX',
    '22' => 'XXX',
    '23' => 'XXXX',
    '24' => 'XXXXX',
    _ => '',
  };
}

/// 兵种底色（BO 7 色）：用于没有图标素材的 HQ / 未知单位。
const Color _kArmor = Color(0xFFF5C518);
const Color _kInfantry = Color(0xFF4E9A51);
const Color _kFires = Color(0xFFE23B3B);
const Color _kAviation = Color(0xFFA9D8DE);
const Color _kSupport = Color(0xFFF2F0EA);
const Color _kLogistics = Color(0xFFC8761D);
const Color _kMaritime = Color(0xFF4A8FB5);
const Color _kUnknown = Color(0xFFDFDCD4);

Color _branchFill(String sidc) {
  final String e = sidc.length == 30 ? sidc.substring(10, 16) : '';
  if (e.startsWith('13')) return _kFires;
  if (e.startsWith('16')) return _kLogistics;
  if (e.startsWith('17')) return _kMaritime;
  if (e.startsWith('1102') ||
      e.startsWith('1103') ||
      e.startsWith('1206') ||
      e.startsWith('1219')) {
    return _kAviation;
  }
  if (e.startsWith('1211') || e.startsWith('1210')) return _kInfantry;
  if (e.startsWith('12')) return _kArmor;
  return _kSupport;
}

class _PlacedNode {
  final OrbatNode node;
  final String path;
  final int key;
  final int parentKey;
  final int depth;
  final Offset pos;
  final int hiddenChildren;

  const _PlacedNode({
    required this.node,
    required this.path,
    required this.key,
    required this.parentKey,
    required this.depth,
    required this.pos,
    required this.hiddenChildren,
  });
}

/// 海报布局：返回摆放结果与画布尺寸。
///
/// 结构页与「海报出图」共用这一份算法；`collapsed` 决定哪些分支收起。
_PosterLayoutResult _computePosterLayout(
  OrbatNode root,
  Set<String> collapsed,
  String? hqName,
) {
  final List<_PlacedNode> placed = <_PlacedNode>[];
  var nextKey = 1;

  Size sizeOf(int depth) =>
      depth == 0 ? const Size(_rootW, _rootH) : const Size(_cardW, _cardH);

  bool hidden(OrbatNode n, String path) =>
      collapsed.contains(path) || n.children.isEmpty;

  // 收起即收拢：尺寸按“当前可见的树”计算，收起的分支不再占位。
  final Map<String, Size> memo = <String, Size>{};
  Size measure(OrbatNode n, String path, int depth) {
    final Size? cached = memo[path];
    if (cached != null) return cached;
    final Size self = sizeOf(depth);
    Size size;
    if (hidden(n, path)) {
      size = self;
    } else {
      final int hqIdx = _hqIndexIn(n, hqName, depth);
      if (hqIdx >= 0) {
        final OrbatNode hq = n.children[hqIdx];
        final Size hqS = measure(
            hq, '$path/${escapePathSeg(hq.uniqueDesignation)}', depth + 1);
        double rowW = 0;
        double rowH = 0;
        int restCount = 0;
        for (var i = 0; i < n.children.length; i++) {
          if (i == hqIdx) continue;
          final OrbatNode c = n.children[i];
          final Size s = measure(
              c, '$path/${escapePathSeg(c.uniqueDesignation)}', depth + 1);
          rowW += s.width;
          rowH = math.max(rowH, s.height);
          restCount++;
        }
        rowW += _siblingGap * math.max(0, restCount - 1);
        size = Size(
          math.max(self.width, math.max(rowW, _hqOffsetX + hqS.width)),
          self.height + _hqGap + hqS.height + _hqBusGap + math.max(rowH, 0),
        );
      } else if (depth == 0) {
        double rowW = _siblingGap * (n.children.length - 1);
        double rowH = 0;
        for (final OrbatNode c in n.children) {
          final Size s = measure(
              c, '$path/${escapePathSeg(c.uniqueDesignation)}', depth + 1);
          rowW += s.width;
          rowH = math.max(rowH, s.height);
        }
        size = Size(math.max(rowW, _rootW), _rootH + _rootGap + rowH);
      } else {
        double colW = 0;
        double stackH = _vGap * (n.children.length - 1);
        for (final OrbatNode c in n.children) {
          final Size s = measure(
              c, '$path/${escapePathSeg(c.uniqueDesignation)}', depth + 1);
          colW = math.max(colW, s.width);
          stackH += s.height;
        }
        size = Size(
          math.max(_cardW, _boxW / 2 + _colGap + colW),
          _cardH + _childGap + stackH,
        );
      }
    }
    memo[path] = size;
    return size;
  }

  void place(
      OrbatNode n, String path, int depth, int parentKey, double x, double y) {
    final int key = nextKey++;
    final Size self = sizeOf(depth);
    placed.add(_PlacedNode(
      node: n,
      path: path,
      key: key,
      parentKey: parentKey,
      depth: depth,
      pos: Offset(x, y),
      hiddenChildren: collapsed.contains(path) ? n.children.length : 0,
    ));
    if (hidden(n, path)) return;

    final double boxCenter = x + _boxW / 2;
    // HQ 专位仍只在根部生效；二级及以下一律竖排。
    final int hqIdx = _hqIndexIn(n, hqName, depth);

    if (hqIdx >= 0) {
      final OrbatNode hq = n.children[hqIdx];
      final String hqPath = '$path/${escapePathSeg(hq.uniqueDesignation)}';
      final Size hqS = measure(hq, hqPath, depth + 1);
      final double hqX = boxCenter + _hqOffsetX;
      final double hqY = y + self.height + _hqGap;
      place(hq, hqPath, depth + 1, key, hqX, hqY);

      final List<OrbatNode> rest = <OrbatNode>[
        for (var i = 0; i < n.children.length; i++)
          if (i != hqIdx) n.children[i],
      ];
      if (rest.isEmpty) return;
      double rowW = _siblingGap * (rest.length - 1);
      for (final OrbatNode c in rest) {
        rowW +=
            measure(c, '$path/${escapePathSeg(c.uniqueDesignation)}', depth + 1)
                .width;
      }
      final double rowY = hqY + hqS.height + _hqBusGap;
      double cx = boxCenter - rowW / 2;
      for (final OrbatNode c in rest) {
        final String cp = '$path/${escapePathSeg(c.uniqueDesignation)}';
        place(c, cp, depth + 1, key, cx, rowY);
        cx += measure(c, cp, depth + 1).width + _siblingGap;
      }
    } else if (depth == 0) {
      double rowW = _siblingGap * (n.children.length - 1);
      for (final OrbatNode c in n.children) {
        rowW +=
            measure(c, '$path/${escapePathSeg(c.uniqueDesignation)}', depth + 1)
                .width;
      }
      double cx = x + _rootW / 2 - rowW / 2;
      for (final OrbatNode c in n.children) {
        final String cp = '$path/${escapePathSeg(c.uniqueDesignation)}';
        place(c, cp, depth + 1, key, cx, y + _rootH + _rootGap);
        cx += measure(c, cp, depth + 1).width + _siblingGap;
      }
    } else {
      final double childX = boxCenter + _colGap;
      double cy = y + _cardH + _childGap;
      for (final OrbatNode c in n.children) {
        final String cp = '$path/${escapePathSeg(c.uniqueDesignation)}';
        place(c, cp, depth + 1, key, childX, cy);
        cy += measure(c, cp, depth + 1).height + _vGap;
      }
    }
  }

  place(root, '根', 0, 0, 0, 0);

  double minX = double.infinity, minY = double.infinity;
  double maxX = -double.infinity, maxY = -double.infinity;
  for (final _PlacedNode p in placed) {
    final Size s = sizeOf(p.depth);
    minX = math.min(minX, p.pos.dx);
    minY = math.min(minY, p.pos.dy);
    maxX = math.max(maxX, p.pos.dx + s.width);
    maxY = math.max(maxY, p.pos.dy + s.height);
  }
  final Offset shift = Offset(_pad - minX, _pad - minY);
  for (var i = 0; i < placed.length; i++) {
    final _PlacedNode p = placed[i];
    placed[i] = _PlacedNode(
      node: p.node,
      path: p.path,
      key: p.key,
      parentKey: p.parentKey,
      depth: p.depth,
      pos: p.pos + shift,
      hiddenChildren: p.hiddenChildren,
    );
  }

  return _PosterLayoutResult(placed, _contentSizeOf(maxX, minX, maxY, minY));
}

Size _contentSizeOf(double maxX, double minX, double maxY, double minY) => Size(
      math.max(maxX - minX, 260) + _pad * 2,
      maxY - minY + _pad * 2 + _legendReserve,
    );

class _PosterLayoutResult {
  final List<_PlacedNode> placed;
  final Size size;
  const _PosterLayoutResult(this.placed, this.size);
}

class _StructureGraphViewState extends State<StructureGraphView>
    with SingleTickerProviderStateMixin {
  final Set<String> _collapsed = <String>{};
  final TransformationController _tc = TransformationController();
  final Map<String, GlobalKey> _nodeKeys = <String, GlobalKey>{};
  final GlobalKey _viewportKey = GlobalKey();

  // 缩放过渡（按钮/适配屏幕用；鼠标滚轮走 InteractiveViewer 自己的平滑）
  late final AnimationController _zoomAnim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
  );
  Matrix4Tween? _zoomTween;
  Matrix4 _zoomGoal = Matrix4.identity();

  // drag state
  OrbatNode? _downNode;
  Offset? _downPos;
  bool _dragging = false;
  OrbatNode? _dragNode;
  Offset? _dragLocal;
  String? _dropPath;
  OrbatNode? _dropNode;
  DropMode? _dropMode;

  // 双击识别（不用 onDoubleTap 是为了不让单击选中延迟 300ms）
  String? _lastTapPath;
  DateTime _lastTapAt = DateTime.fromMillisecondsSinceEpoch(0);

  // layout cache
  String _layoutSig = '';

  /// 当前文档指纹（名称 + 节点数）：变化时才重新适配屏幕。
  String _rootSig = '';
  Size _contentSize = Size.zero;
  List<_PlacedNode> _placed = <_PlacedNode>[];
  bool _centered = false;

  @override
  void initState() {
    super.initState();
    _collapseToTopLevel();
    _zoomAnim.addListener(() {
      final Matrix4Tween? t = _zoomTween;
      if (t == null) return;
      _tc.value = t.transform(Curves.easeOutCubic.transform(_zoomAnim.value));
    });
  }

  @override
  void dispose() {
    _zoomAnim.dispose();
    super.dispose();
  }

  void _collapseToTopLevel() {
    _collapsed.clear();
    if (widget.root.count <= 20) return;
    for (final child in widget.root.children) {
      if (child.children.isNotEmpty) {
        _collapsed.add('根/${escapePathSeg(child.uniqueDesignation)}');
      }
    }
  }

  Map<String, List<ValidationIssue>> get _issuesByPath {
    final map = <String, List<ValidationIssue>>{};
    for (final i in widget.report?.issues ?? const <ValidationIssue>[]) {
      map.putIfAbsent(i.path, () => <ValidationIssue>[]).add(i);
    }
    return map;
  }

  // ---------------------------------------------------------------- layout

  void _ensureLayout() {
    final String sig = '${widget.revision}|${identityHashCode(widget.root)}|'
        '${_collapsed.join(",")}|${widget.hqName ?? ''}';
    if (sig == _layoutSig && _placed.isNotEmpty) return;

    final _PosterLayoutResult layout =
        _computePosterLayout(widget.root, _collapsed, widget.hqName);
    _placed = layout.placed;
    _contentSize = layout.size;
    _layoutSig = sig;

    final String rootSig =
        '${widget.root.uniqueDesignation}|${widget.root.count}';
    if (rootSig != _rootSig) {
      _rootSig = rootSig;
      _centered = false;
    }
  }

  // ---------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    const OnyxSemanticColors onyx = OnyxSemanticColors.light;
    _ensureLayout();
    _nodeKeys.clear();
    final Map<String, List<ValidationIssue>> issues = _issuesByPath;
    final Map<int, _PlacedNode> byKey = <int, _PlacedNode>{
      for (final p in _placed) p.key: p,
    };

    final Widget canvas = SizedBox(
      width: _contentSize.width,
      height: _contentSize.height,
      child: Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          Positioned.fill(
            child: CustomPaint(
              painter: _EdgePainter(
                placed: _placed,
                byKey: byKey,
                color: onyx.ink3.withValues(alpha: 0.85),
                hqName: widget.hqName,
              ),
            ),
          ),
          for (final p in _placed)
            Positioned(
              left: p.pos.dx,
              top: p.pos.dy,
              width: p.depth == 0 ? _rootW : _cardW,
              height: p.depth == 0 ? _rootH : _cardH,
              child: _buildNode(p, issues, onyx),
            ),
          // 海报页脚与图例：放在画布内（随缩放），不遮挡节点。
          Positioned(
            left: _pad,
            bottom: _pad,
            child: IgnorePointer(
              child: Text(
                '${tr('编制图生成器')} · ${tr('结构图')}',
                style: onyxText(size: 11, color: onyx.ink3),
              ),
            ),
          ),
          Positioned(
            right: _pad,
            bottom: _pad,
            child: const IgnorePointer(child: _LegendPanel()),
          ),
        ],
      ),
    );

    return ColoredBox(
      color: _paperBg,
      child: Stack(
        key: _viewportKey,
        children: <Widget>[
          Positioned.fill(
            child: LayoutBuilder(
              builder: (context, constraints) {
                _maybeCenter(constraints.biggest);
                return InteractiveViewer(
                  transformationController: _tc,
                  constrained: false,
                  panEnabled: !_dragging,
                  scaleEnabled: !_dragging,
                  boundaryMargin: const EdgeInsets.all(600),
                  minScale: 0.2,
                  maxScale: 2.5,
                  scaleFactor: 800,
                  trackpadScrollCausesScale: true,
                  onInteractionStart: (_) => _zoomAnim.stop(),
                  child: Listener(
                    onPointerSignal: _onPointerSignal,
                    child: canvas,
                  ),
                );
              },
            ),
          ),
          if (_dragNode != null && _dragLocal != null)
            Positioned(
              left: _dragLocal!.dx + 14,
              top: _dragLocal!.dy + 8,
              child: IgnorePointer(child: _dragGhost(_dragNode!)),
            ),
          Positioned(
            right: 8,
            top: 8,
            child: Row(
              children: <Widget>[
                _miniButton(Icons.add, tr('放大'), () => _zoom(1.2)),
                const SizedBox(width: 6),
                _miniButton(Icons.remove, tr('缩小'), () => _zoom(1 / 1.2)),
                const SizedBox(width: 6),
                _miniButton(
                    Icons.fit_screen_outlined, tr('适配屏幕'), () => _fitContent()),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNode(
    _PlacedNode p,
    Map<String, List<ValidationIssue>> issues,
    OnyxSemanticColors onyx,
  ) {
    final List<ValidationIssue> nodeIssues =
        issues[p.path] ?? const <ValidationIssue>[];
    final bool red = nodeIssues.any((i) => i.level == 'red');
    final bool warn = nodeIssues.any((i) => i.level == 'warn');
    final bool selected = widget.selectedPath == p.path;
    final bool hover = _dropPath == p.path && _dragNode != null;
    final bool isHq = p.depth == 1 &&
        widget.hqName != null &&
        p.node.uniqueDesignation.trim() == widget.hqName!.trim();

    final VoidCallback? onTap = () {
      final DateTime now = DateTime.now();
      final bool doubleTap = _lastTapPath == p.path &&
          now.difference(_lastTapAt) < const Duration(milliseconds: 400);
      _lastTapPath = doubleTap ? null : p.path;
      _lastTapAt = now;
      if (doubleTap) {
        widget.onEdit?.call(p.node, p.path);
        return;
      }
      widget.onSelect?.call(p.node, p.path);
    };
    final VoidCallback? onToggle = (!widget.canEdit || p.node.children.isEmpty)
        ? null
        : () {
            setState(() {
              if (!_collapsed.remove(p.path)) {
                _collapsed.add(p.path);
              }
            });
          };

    Widget card = p.depth == 0
        ? _TitleBanner(
            node: p.node,
            selected: selected,
            red: red,
            warn: warn,
            onTap: onTap,
          )
        : _NodeCard(
            node: p.node,
            selected: selected,
            red: red,
            warn: warn,
            collapsedChildren: p.hiddenChildren,
            hq: isHq,
            showGrip: widget.canEdit,
            onTap: onTap,
            onToggle: onToggle,
            onMoveTap: widget.onMoveDialog == null
                ? null
                : () => widget.onMoveDialog!(p.node),
          );

    if (widget.canEdit && p.depth > 0) {
      card = Listener(
        onPointerDown: (e) {
          if (e.buttons != kPrimaryButton) return;
          _downNode = p.node;
          _downPos = e.position;
        },
        onPointerMove: (e) {
          if (_dragNode == null) {
            if (_downNode == null || _downPos == null) return;
            if ((e.position - _downPos!).distance < 8) return;
            setState(() {
              _dragNode = _downNode;
              _dragging = true;
              _dragLocal = _toLocal(e.position);
            });
            _updateDrop(e.position);
            return;
          }
          setState(() => _dragLocal = _toLocal(e.position));
          _updateDrop(e.position);
        },
        onPointerUp: (_) {
          if (_dragNode != null) {
            _commitDrop();
          }
          _downNode = null;
          _downPos = null;
        },
        child: card,
      );
    }

    if (widget.onContextMenu != null) {
      card = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onSecondaryTapDown: (TapDownDetails d) =>
            widget.onContextMenu!(p.node, p.path, d.globalPosition),
        child: card,
      );
    }

    final key = _nodeKeys.putIfAbsent(p.path, () => GlobalKey());
    return KeyedSubtree(
      key: key,
      child: Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          card,
          if (hover)
            Positioned(
              top: -20,
              left: 0,
              child: _hoverBadge(_dropMode ?? DropMode.child),
            ),
        ],
      ),
    );
  }

  Size _lastViewport = Size.zero;

  void _maybeCenter(Size viewport) {
    if (viewport.isEmpty) return;
    // 视口尺寸变化（窗口缩放/侧栏折叠）时重新适配；展开/收起不改变视口，不触发。
    final bool resized = (viewport.width - _lastViewport.width).abs() > 8 ||
        (viewport.height - _lastViewport.height).abs() > 8;
    _lastViewport = viewport;
    if (_centered && !resized) return;
    _centered = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _fitContent(viewport);
    });
  }

  void _fitContent([Size? viewport]) {
    final Size vp =
        viewport ?? (_viewportKey.currentContext?.size ?? const Size(800, 600));
    if (_contentSize.width <= 0 || _contentSize.height <= 0) return;
    // 下限 0.35：保证「适配屏幕」总能装下整棵树；太小就手动 + 放大。
    final double sx = vp.width / _contentSize.width;
    final double sy = vp.height / _contentSize.height;
    final double scale = math.min(sx, sy).clamp(0.2, 1.0);
    final double tx = (vp.width - _contentSize.width * scale) / 2;
    // 竖向居中：内容比视口矮时居中，比视口高时从顶部开始（保证标题横幅可见）。
    final double freeY = vp.height - _contentSize.height * scale;
    final double ty = freeY > 0 ? freeY / 2 : -_pad * scale * 0.25;
    _animateMatrix(Matrix4.identity()
      ..translate(tx, ty)
      ..scale(scale, scale));
  }

  void _animateMatrix(Matrix4 target,
      [Duration duration = const Duration(milliseconds: 180)]) {
    _zoomAnim.stop();
    _zoomAnim.duration = duration;
    _zoomGoal = target;
    _zoomTween = Matrix4Tween(begin: _tc.value.clone(), end: target);
    _zoomAnim.forward(from: 0);
  }

  void _zoom(double factor) {
    final Size vp = _viewportKey.currentContext?.size ?? const Size(800, 600);
    if (vp.isEmpty) return;
    _zoomAt(Offset(vp.width / 2, vp.height / 2), factor);
  }

  /// 以 [focal]（视口坐标）为焦点缩放；连续滚轮以“目标矩阵”为基准接力。
  void _zoomAt(Offset focal, double factor,
      [Duration duration = const Duration(milliseconds: 180)]) {
    final Matrix4 base =
        _zoomAnim.isAnimating ? _zoomGoal.clone() : _tc.value.clone();
    final double curScale = base.getMaxScaleOnAxis();
    final double target = (curScale * factor).clamp(0.2, 2.5);
    if ((target - curScale).abs() < 0.001) return;
    final double k = target / curScale;
    final Matrix4 zoom = Matrix4.identity()
      ..translate(focal.dx, focal.dy)
      ..scale(k, k)
      ..translate(-focal.dx, -focal.dy);
    _animateMatrix(zoom.multiplied(base), duration);
  }

  /// 滚轮：接管缩放，短缓动（惯性感），焦点跟随鼠标。
  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    GestureBinding.instance.pointerSignalResolver.register(event,
        (PointerSignalEvent ev) {
      final RenderBox? box =
          _viewportKey.currentContext?.findRenderObject() as RenderBox?;
      if (box == null) return;
      final PointerScrollEvent se = ev as PointerScrollEvent;
      final Offset focal = box.globalToLocal(se.position);
      final double factor = math.exp(-se.scrollDelta.dy / 900.0);
      _zoomAt(focal, factor, const Duration(milliseconds: 110));
    });
  }

  // ---------------------------------------------------------------- drag

  Offset _toLocal(Offset global) {
    final RenderBox? box =
        _viewportKey.currentContext?.findRenderObject() as RenderBox?;
    return box == null ? global : box.globalToLocal(global);
  }

  void _updateDrop(Offset global) {
    String? path;
    OrbatNode? node;
    DropMode? mode;
    for (final entry in _nodeKeys.entries) {
      final RenderBox? box =
          entry.value.currentContext?.findRenderObject() as RenderBox?;
      if (box == null) continue;
      final Rect rect = box.localToGlobal(Offset.zero) & box.size;
      if (!rect.contains(global)) continue;
      final OrbatNode? candidate =
          _placed.where((p) => p.path == entry.key).firstOrNull?.node;
      if (candidate == null || identical(candidate, _dragNode)) continue;
      path = entry.key;
      node = candidate;
      final double dy = box.globalToLocal(global).dy;
      final double h = box.size.height;
      mode = identical(candidate, widget.root)
          ? DropMode.child
          : dy < h * 0.3
              ? DropMode.before
              : dy > h * 0.7
                  ? DropMode.after
                  : DropMode.child;
      break;
    }
    if (_dropPath != path || _dropMode != mode) {
      setState(() {
        _dropPath = path;
        _dropNode = node;
        _dropMode = mode;
      });
    }
  }

  void _commitDrop() {
    final OrbatNode? dragged = _dragNode;
    final OrbatNode? target = _dropNode;
    final DropMode? mode = _dropMode;
    setState(_resetDrag);
    if (dragged != null &&
        target != null &&
        mode != null &&
        !identical(target, dragged)) {
      widget.onMove?.call(dragged, target, mode);
    }
  }

  void _resetDrag() {
    _dragging = false;
    _dragNode = null;
    _dragLocal = null;
    _dropPath = null;
    _dropNode = null;
    _dropMode = null;
  }

  Widget _dragGhost(OrbatNode node) {
    const OnyxSemanticColors onyx = OnyxSemanticColors.light;
    return Material(
      color: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: onyx.sheet,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: onyx.accent),
        ),
        child: Text(node.uniqueDesignation,
            style: onyxSerif(size: 13, color: onyx.ink)),
      ),
    );
  }

  Widget _hoverBadge(DropMode mode) {
    const OnyxSemanticColors onyx = OnyxSemanticColors.light;
    final String text = switch (mode) {
      DropMode.child => tr('成为下级'),
      DropMode.before => tr('插到前面'),
      DropMode.after => tr('插到后面'),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: onyx.accent,
        borderRadius: BorderRadius.circular(OnyxRadii.full),
      ),
      child: Text(text,
          style: onyxText(
              size: 10.5, weight: FontWeight.w700, color: Colors.white)),
    );
  }

  Widget _miniButton(IconData icon, String tooltip, VoidCallback onTap) {
    const OnyxSemanticColors onyx = OnyxSemanticColors.light;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: onyx.sheet,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(OnyxRadii.full),
          side: BorderSide(color: onyx.hairline, width: 0.5),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(OnyxRadii.full),
          onTap: onTap,
          child: SizedBox(
            width: 30,
            height: 30,
            child: Icon(icon, size: 16, color: onyx.ink2),
          ),
        ),
      ),
    );
  }
}

class _EdgePainter extends CustomPainter {
  final List<_PlacedNode> placed;
  final Map<int, _PlacedNode> byKey;
  final Color color;
  final String? hqName;

  _EdgePainter({
    required this.placed,
    required this.byKey,
    required this.color,
    this.hqName,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..strokeWidth = 1.1
      ..style = PaintingStyle.stroke;

    final Map<int, List<_PlacedNode>> kids = <int, List<_PlacedNode>>{};
    for (final p in placed) {
      if (p.parentKey == 0) continue;
      kids.putIfAbsent(p.parentKey, () => <_PlacedNode>[]).add(p);
    }

    for (final MapEntry<int, List<_PlacedNode>> entry in kids.entries) {
      final _PlacedNode? parent = byKey[entry.key];
      if (parent == null) continue;
      final List<_PlacedNode> children = entry.value;
      final double parentBottom =
          parent.pos.dy + (parent.depth == 0 ? _rootH : _cardH);
      final double parentCenter = parent.pos.dx + _boxW / 2;
      final bool hasHq = _hqIndexIn(parent.node, hqName, parent.depth) >= 0;
      final String? hq = hasHq ? hqName : null;

      if (hasHq) {
        final _PlacedNode? hqNode = children
            .firstWhereOrNull((c) => c.node.uniqueDesignation.trim() == hq);
        if (hqNode != null) {
          final double midY = hqNode.pos.dy + _glyphH + _boxH / 2;
          canvas.drawPath(
            Path()
              ..moveTo(parentCenter, parentBottom)
              ..lineTo(parentCenter, midY)
              ..lineTo(hqNode.pos.dx, midY),
            paint,
          );
        }
        final List<_PlacedNode> rest = children
            .where((c) => c.node.uniqueDesignation.trim() != hq)
            .toList(growable: false);
        if (rest.isNotEmpty) {
          double busY = double.infinity;
          double left = double.infinity;
          double right = -double.infinity;
          for (final _PlacedNode c in rest) {
            busY = math.min(busY, c.pos.dy);
            final double cx = c.pos.dx + _boxW / 2;
            left = math.min(left, cx);
            right = math.max(right, cx);
          }
          busY -= 12;
          final Path p = Path()
            ..moveTo(parentCenter, parentBottom)
            ..lineTo(parentCenter, busY)
            ..moveTo(left, busY)
            ..lineTo(right, busY);
          for (final _PlacedNode c in rest) {
            final double cx = c.pos.dx + _boxW / 2;
            p
              ..moveTo(cx, busY)
              ..lineTo(cx, c.pos.dy);
          }
          canvas.drawPath(p, paint);
        }
      } else if (parent.depth == 0) {
        // 主节点 → 第一级：竖线 → 宽横杠 → 每个一级节点顶边正中的短竖线。
        double busY = double.infinity;
        double left = double.infinity;
        double right = -double.infinity;
        for (final _PlacedNode c in children) {
          busY = math.min(busY, c.pos.dy);
          final double cx = c.pos.dx + _boxW / 2;
          left = math.min(left, cx);
          right = math.max(right, cx);
        }
        busY -= 18;
        final Path p = Path()
          ..moveTo(parentCenter, parentBottom)
          ..lineTo(parentCenter, busY)
          ..moveTo(left, busY)
          ..lineTo(right, busY);
        for (final _PlacedNode c in children) {
          final double cx = c.pos.dx + _boxW / 2;
          p
            ..moveTo(cx, busY)
            ..lineTo(cx, c.pos.dy);
        }
        canvas.drawPath(p, paint);
      } else {
        // 一级以下：竖轨 + 每个子节点左边中点的短横线。
        final Path p = Path()..moveTo(parentCenter, parentBottom);
        double lastMid = parentBottom;
        for (final _PlacedNode c in children) {
          final double midY = c.pos.dy + _glyphH + _boxH / 2;
          lastMid = math.max(lastMid, midY);
          p
            ..moveTo(parentCenter, midY)
            ..lineTo(c.pos.dx, midY);
        }
        p
          ..moveTo(parentCenter, parentBottom)
          ..lineTo(parentCenter, lastMid);
        canvas.drawPath(p, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _EdgePainter oldDelegate) =>
      oldDelegate.placed != placed || oldDelegate.color != color;
}

/// 军标框（海报风）：框上方梯队符号，框内兵种图标或灰框。
class _PosterBox extends StatelessWidget {
  final OrbatNode node;
  final bool red;
  final bool warn;
  final bool selected;
  final bool hq;

  const _PosterBox({
    required this.node,
    this.red = false,
    this.warn = false,
    this.selected = false,
    this.hq = false,
  });

  @override
  Widget build(BuildContext context) {
    const OnyxSemanticColors onyx = OnyxSemanticColors.light;
    final String? asset = sidcSymbolAsset(node.sidc);
    final String glyph = _echelonGlyph(node.sidc);

    final Color fill = asset != null
        ? _branchFill(node.sidc)
        : (hq ? _branchFill(node.sidc) : _kUnknown);
    final Color border = selected ? onyx.accent : const Color(0xFF161616);

    return SizedBox(
      width: _boxW,
      height: _boxH + _glyphH,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          SizedBox(
            height: _glyphH,
            child: Center(
              child: Text(
                glyph,
                maxLines: 1,
                style: onyxText(
                  size: 20,
                  weight: FontWeight.w800,
                  color: selected ? onyx.accent : onyx.ink2,
                  height: 1.0,
                ),
              ),
            ),
          ),
          SizedBox(
            width: _boxW,
            height: _boxH,
            child: Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                Positioned.fill(
                  child: Container(
                    decoration: BoxDecoration(
                      color: fill,
                      // 有图标素材时，素材自带黑框，再画一圈会出现“双线”。
                      border: (asset == null || selected)
                          ? Border.all(
                              color: border,
                              width: selected ? 2 : 1.2,
                            )
                          : null,
                    ),
                    child: asset != null
                        ? Image.asset(
                            asset,
                            fit: BoxFit.fill,
                            filterQuality: FilterQuality.high,
                            errorBuilder: (BuildContext context, Object error,
                                    StackTrace? stack) =>
                                _plainFace(context, hq, fill),
                          )
                        : _plainFace(context, hq, fill),
                  ),
                ),
                if (red || warn)
                  Positioned(
                    right: -3,
                    top: -3,
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: red ? onyx.validationRed : onyx.validationAmber,
                        shape: BoxShape.circle,
                        border: Border.all(color: onyx.sheet, width: 1.2),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _plainFace(BuildContext context, bool hq, Color fill) {
    const OnyxSemanticColors onyx = OnyxSemanticColors.light;
    if (hq) {
      // HQ/副主官：框内一条横带 + 梯形符号（符号画在框上方）。
      return Column(
        children: <Widget>[
          Container(
            height: _boxH * 0.28,
            decoration: const BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: Color(0xFF161616),
                  width: 1.1,
                ),
              ),
            ),
          ),
          const Expanded(child: SizedBox.shrink()),
        ],
      );
    }
    return Center(
      child: Text(
        '?',
        style: onyxText(
          size: 16,
          weight: FontWeight.w700,
          color: onyx.ink3,
        ),
      ),
    );
  }
}

/// 顶部标题横幅：军标 + 大号名称 + 副标题。
class _TitleBanner extends StatelessWidget {
  final OrbatNode node;
  final bool selected;
  final bool red;
  final bool warn;
  final VoidCallback? onTap;

  const _TitleBanner({
    required this.node,
    required this.selected,
    required this.red,
    required this.warn,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    const OnyxSemanticColors onyx = OnyxSemanticColors.light;
    final String subtitle = node.additionalInformation.trim().isNotEmpty
        ? node.additionalInformation.trim()
        : (Sidc.parse(node.sidc)?.entityName ?? '');
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: SizedBox(
        width: _rootW,
        height: _rootH,
        child: Row(
          children: <Widget>[
            _PosterBox(
              node: node,
              red: red,
              warn: warn,
              selected: selected,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Text(
                    node.uniqueDesignation,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: onyxSerif(
                      size: 27,
                      weight: FontWeight.w800,
                      color: onyx.ink,
                    ),
                  ),
                  if (subtitle.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: onyxText(size: 13.5, color: onyx.ink2),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NodeCard extends StatelessWidget {
  final OrbatNode node;
  final bool selected;
  final bool red;
  final bool warn;
  final bool hq;
  final int collapsedChildren;
  final bool showGrip;
  final VoidCallback? onMoveTap;
  final VoidCallback? onTap;
  final VoidCallback? onToggle;

  const _NodeCard({
    required this.node,
    required this.selected,
    required this.red,
    required this.warn,
    this.hq = false,
    required this.collapsedChildren,
    this.showGrip = false,
    this.onMoveTap,
    this.onTap,
    this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    const OnyxSemanticColors onyx = OnyxSemanticColors.light;
    final bool collapsed = collapsedChildren > 0;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: SizedBox(
        width: _cardW,
        height: _cardH,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            _PosterBox(
              node: node,
              red: red,
              warn: warn,
              selected: selected,
              hq: hq,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          node.uniqueDesignation,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: onyxSerif(
                            size: 15,
                            weight: FontWeight.w700,
                            color: onyx.ink,
                          ),
                        ),
                      ),
                      if (showGrip)
                        InkWell(
                          onTap: onMoveTap,
                          borderRadius: BorderRadius.circular(6),
                          child: Padding(
                            padding: const EdgeInsets.all(2),
                            child: Icon(Icons.drag_indicator,
                                size: 13,
                                color: onyx.ink3.withValues(alpha: 0.7)),
                          ),
                        ),
                    ],
                  ),
                  if (node.additionalInformation.trim().isNotEmpty) ...<Widget>[
                    const SizedBox(height: 2),
                    Text(
                      node.additionalInformation,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: onyxText(size: 11, color: onyx.ink2, height: 1.15),
                    ),
                  ],
                  if (node.children.isNotEmpty && onToggle != null) ...<Widget>[
                    const SizedBox(height: 3),
                    Tooltip(
                      message: tr('展开/收起下级'),
                      child: InkWell(
                        onTap: onToggle,
                        borderRadius: BorderRadius.circular(6),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 2, vertical: 1),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Icon(
                                collapsed
                                    ? Icons.chevron_right
                                    : Icons.expand_more,
                                size: 13,
                                color: collapsed ? onyx.accent : onyx.ink3,
                              ),
                              Text(
                                '${node.children.length} ${tr('下属')}',
                                style: onyxText(
                                  size: 10.5,
                                  weight: FontWeight.w600,
                                  color: collapsed ? onyx.accent : onyx.ink3,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 图例（固定在视口右下，不随缩放）。
class _LegendPanel extends StatelessWidget {
  const _LegendPanel();

  static const List<(Color, String)> _branches = <(Color, String)>[
    (_kArmor, '装甲 / 侦察'),
    (_kInfantry, '步兵'),
    (_kFires, '炮兵 / 防空'),
    (_kAviation, '陆航 / 无人机'),
    (_kSupport, '战斗支援 / 卫勤'),
    (_kLogistics, '保障'),
    (_kMaritime, '海运 / 海军'),
  ];

  @override
  Widget build(BuildContext context) {
    const OnyxSemanticColors onyx = OnyxSemanticColors.light;
    return Container(
      width: 196,
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 9),
      decoration: BoxDecoration(
        color: onyx.sheet.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: onyx.hairline, width: 0.6),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            tr('图例'),
            style: onyxSerif(size: 14, weight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          for (final (Color c, String label) in _branches)
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Row(
                children: <Widget>[
                  Container(
                    width: 11,
                    height: 11,
                    decoration: BoxDecoration(
                      color: c,
                      border: Border.all(
                          color: const Color(0xFF161616), width: 0.9),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(label,
                      style:
                          onyxText(size: 11, color: onyx.ink2, height: 1.15)),
                ],
              ),
            ),
          const SizedBox(height: 2),
          Divider(color: onyx.hairline, height: 8, thickness: 0.6),
          Text(
            '梯队  I 连 · II 营 · III 团\n      X 旅 · XX 师 · XXX 军',
            style: onyxText(size: 10, color: onyx.ink3, height: 1.35),
          ),
        ],
      ),
    );
  }
}

/// 海报的自然尺寸（与 `PosterExportView` 一致），供出图时计算缩放与分辨率。
Size posterContentSize(
  OrbatNode root, {
  String? hqName,
  Set<String> collapsed = const <String>{},
}) =>
    _computePosterLayout(root, collapsed, hqName).size;

/// 静态海报（供出图使用）：白底、含标题横幅 / 图例 / 页脚，不含交互。
///
/// 与结构页共用 `_computePosterLayout`，默认按「全部展开」出图。
class PosterExportView extends StatelessWidget {
  final OrbatNode root;
  final String? hqName;
  final Set<String> collapsed;

  const PosterExportView({
    super.key,
    required this.root,
    this.hqName,
    this.collapsed = const <String>{},
  });

  @override
  Widget build(BuildContext context) {
    final _PosterLayoutResult layout =
        _computePosterLayout(root, collapsed, hqName);
    final Map<int, _PlacedNode> byKey = <int, _PlacedNode>{
      for (final _PlacedNode p in layout.placed) p.key: p,
    };
    return SizedBox(
      width: layout.size.width,
      height: layout.size.height,
      child: ColoredBox(
        color: const Color(0xFFFFFFFF),
        child: Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            Positioned.fill(
              child: CustomPaint(
                painter: _EdgePainter(
                  placed: layout.placed,
                  byKey: byKey,
                  color: const Color(0xFF8C8A84),
                  hqName: hqName,
                ),
              ),
            ),
            for (final _PlacedNode p in layout.placed)
              Positioned(
                left: p.pos.dx,
                top: p.pos.dy,
                width: p.depth == 0 ? _rootW : _cardW,
                height: p.depth == 0 ? _rootH : _cardH,
                child: p.depth == 0
                    ? _TitleBanner(
                        node: p.node,
                        selected: false,
                        red: false,
                        warn: false,
                      )
                    : _NodeCard(
                        node: p.node,
                        selected: false,
                        red: false,
                        warn: false,
                        hq: hqName != null &&
                            p.depth == 1 &&
                            p.node.uniqueDesignation.trim() == hqName!.trim(),
                        collapsedChildren: 0,
                      ),
              ),
            Positioned(
              left: _pad,
              bottom: _pad,
              child: Text(
                '编制图生成器 · 海报',
                style: onyxText(size: 11, color: const Color(0xFFA3A09A)),
              ),
            ),
            Positioned(
              right: _pad,
              bottom: _pad,
              child: const _LegendPanel(),
            ),
          ],
        ),
      ),
    );
  }
}
