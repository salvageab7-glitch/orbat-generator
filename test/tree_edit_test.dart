/// 011 P2：tree_edit 纯逻辑自检（不依赖 Flutter）。
///
/// 运行：`dart run test\tree_edit_test.dart`
library;

import 'dart:io';

import '../lib/core/orbat.dart';
import '../lib/core/tree_edit.dart';

var pass = 0;
var fail = 0;

void check(String name, bool ok) {
  if (ok) {
    pass++;
    stdout.writeln('  PASS  $name');
  } else {
    fail++;
    stdout.writeln('  FAIL  $name');
  }
}

OrbatNode n(String name, [List<OrbatNode>? children]) => OrbatNode(
      uniqueDesignation: name,
      additionalInformation: '',
      sidc: '130310001211000000000000000000',
      children: children,
    );

void main() {
  final c = n('C');
  final d = n('D');
  final b = n('B', [c, d]);
  final e = n('E');
  final root = n('根', [b, e]);

  // 1) 改父级：C 移到 E 下面
  final move1 = planMove(root: root, node: c, target: e, mode: DropMode.child);
  move1.apply();
  check('改父级：B 不再含 C', !b.children.contains(c));
  check('改父级：E 含 C', identical(e.children.last, c));
  move1.revert();
  check('撤销改父级：C 回到 B[0]', identical(b.children.first, c));

  // 2) 同级排序：B 移到 E 后面
  final move2 = planMove(root: root, node: b, target: e, mode: DropMode.after);
  move2.apply();
  check('排序：B 在 E 之后', identical(root.children.last, b));
  move2.revert();
  check('撤销排序：B 回到首位', identical(root.children.first, b));

  // 3) 移到自己的下级 → 拒绝
  var rejected = false;
  try {
    planMove(root: root, node: b, target: c, mode: DropMode.child);
  } on TreeEditException {
    rejected = true;
  }
  check('拒绝拖到自己的下级', rejected);

  // 4) 根不能拖
  var rootRejected = false;
  try {
    planMove(root: root, node: root, target: e, mode: DropMode.child);
  } on TreeEditException {
    rootRejected = true;
  }
  check('根节点不可拖动', rootRejected);

  // 5) 同父移动：C 移到 D 后面
  final move3 = planMove(root: root, node: c, target: d, mode: DropMode.after);
  move3.apply();
  check('同父排序：B=[D,C]',
      identical(b.children[0], d) && identical(b.children[1], c));
  move3.revert();
  check('撤销同父：B=[C,D]',
      identical(b.children[0], c) && identical(b.children[1], d));

  // 6) 新增：插入 -> 撤销 -> 重做
  final fresh = OrbatNode(
      uniqueDesignation: '新单位', additionalInformation: '', sidc: c.sidc);
  final ins =
      NodeInsert(root: root, parent: b, index: b.children.length, node: fresh);
  ins.apply();
  check('新增下级', identical(b.children.last, fresh));
  ins.revert();
  check('撤销新增', !b.children.contains(fresh));
  ins.apply();
  check('重做新增', identical(b.children.last, fresh));

  // 7) 删除子树 -> 撤销还原
  final before = c.count;
  final rem =
      NodeRemove(root: root, parent: b, index: b.children.indexOf(c), node: c);
  rem.apply();
  check('删除子树', !b.children.contains(c));
  rem.revert();
  check('撤销删除', b.children.contains(c) && c.count == before);

  // 8) 根节点不可删
  var rootDelRejected = false;
  try {
    NodeRemove(root: root, parent: root, index: 0, node: root).apply();
  } on TreeEditException {
    rootDelRejected = true;
  }
  check('根节点不可删除', rootDelRejected);

  // 9) 同级重名自动加序号
  final parent = b;
  final n1 = uniqueChildName(parent, '校验重名');
  parent.children.add(OrbatNode(
      uniqueDesignation: n1, additionalInformation: '', sidc: c.sidc));
  final n2 = uniqueChildName(parent, '校验重名');
  check('重名自动加序号', n1 == '校验重名' && n2 == '校验重名 2');
  parent.children.removeLast();

  // 10) 路径工具
  check('nodeAtPath', identical(nodeAtPath(root, '根/B/C'), c));
  check('parentOfPath', identical(parentOfPath(root, '根/B/C'), b));
  check('parentOfPath(根)', parentOfPath(root, '根') == null);

  // 6) 路径
  check('路径', pathOf(root, c) == '根/B/C');

  stdout.writeln('\n=== 结果: PASS $pass / FAIL $fail ===');
  exit(fail == 0 ? 0 : 1);
}
