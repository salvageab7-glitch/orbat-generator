import 'orbat.dart';

/// 结构编辑：移动节点的纯数据操作（011 P2）。
///
/// 只改 `children` 列表的成员与顺序，不动节点字段；所有操作可逆，
/// 便于撤销栈与“先应用再校验，失败回滚”。
enum DropMode { child, before, after }

class TreeEditException implements Exception {
  final String message;
  const TreeEditException(this.message);
  @override
  String toString() => message;
}

/// 可撤销的树编辑（移动 / 新增 / 删除）。
abstract class TreeEdit {
  OrbatNode get root;
  void apply();
  void revert();
}

class TreeMove implements TreeEdit {
  @override
  final OrbatNode root;
  final OrbatNode node;
  final OrbatNode oldParent;
  final int oldIndex;
  final OrbatNode newParent;
  final int newIndex;

  TreeMove({
    required this.root,
    required this.node,
    required this.oldParent,
    required this.oldIndex,
    required this.newParent,
    required this.newIndex,
  });

  @override
  void apply() {
    if (oldParent == newParent) {
      // 同父：先移除再按目标下标插入（移除后下标会左移，需校正）。
      oldParent.children.remove(node);
      final int index = newIndex > oldIndex ? newIndex - 1 : newIndex;
      oldParent.children
          .insert(index.clamp(0, oldParent.children.length), node);
      return;
    }
    oldParent.children.remove(node);
    newParent.children
        .insert(newIndex.clamp(0, newParent.children.length), node);
  }

  @override
  void revert() {
    if (oldParent == newParent) {
      newParent.children.remove(node);
      oldParent.children
          .insert(oldIndex.clamp(0, oldParent.children.length), node);
      return;
    }
    newParent.children.remove(node);
    oldParent.children
        .insert(oldIndex.clamp(0, oldParent.children.length), node);
  }
}

/// 新增节点：插到 `parent.children[index]`。
class NodeInsert implements TreeEdit {
  @override
  final OrbatNode root;
  final OrbatNode parent;
  final int index;
  final OrbatNode node;

  NodeInsert({
    required this.root,
    required this.parent,
    required this.index,
    required this.node,
  });

  @override
  void apply() {
    parent.children.insert(index.clamp(0, parent.children.length), node);
  }

  @override
  void revert() {
    parent.children.remove(node);
  }
}

/// 删除节点（含整棵子树）：移除 `parent.children[index]`。
///
/// `revert()` 把原对象插回原位，子树结构原样保留。
class NodeRemove implements TreeEdit {
  @override
  final OrbatNode root;
  final OrbatNode parent;
  final int index;
  final OrbatNode node;

  NodeRemove({
    required this.root,
    required this.parent,
    required this.index,
    required this.node,
  });

  @override
  void apply() {
    if (identical(parent, node)) {
      throw const TreeEditException('不能删除根节点');
    }
    parent.children.remove(node);
  }

  @override
  void revert() {
    parent.children.insert(index.clamp(0, parent.children.length), node);
  }
}

/// 按路径取节点：`根/甲/乙`。
OrbatNode? nodeAtPath(OrbatNode root, String path) {
  final List<String> parts = path.split('/');
  if (parts.isEmpty || parts.first != '根') return null;
  OrbatNode cur = root;
  for (var i = 1; i < parts.length; i++) {
    OrbatNode? next;
    for (final OrbatNode c in cur.children) {
      if (escapePathSeg(c.uniqueDesignation) == parts[i]) {
        next = c;
        break;
      }
    }
    if (next == null) return null;
    cur = next;
  }
  return cur;
}

/// 路径的父节点；根节点返回 null。
OrbatNode? parentOfPath(OrbatNode root, String path) {
  final int idx = path.lastIndexOf('/');
  if (idx <= 0) return null;
  return nodeAtPath(root, path.substring(0, idx));
}

/// 同级唯一名称：`新单位`、`新单位 2`、`新单位 3`…
String uniqueChildName(OrbatNode parent, String base, {OrbatNode? except}) {
  final Set<String> used = <String>{
    for (final OrbatNode c in parent.children)
      if (!identical(c, except)) c.uniqueDesignation,
  };
  if (!used.contains(base)) return base;
  for (var i = 2; i < 10000; i++) {
    final String candidate = '$base $i';
    if (!used.contains(candidate)) return candidate;
  }
  return '$base ${DateTime.now().millisecondsSinceEpoch}';
}

OrbatNode? parentOf(OrbatNode root, OrbatNode node) {
  if (identical(root, node)) return null;
  for (final child in root.children) {
    if (identical(child, node)) return root;
    final found = parentOf(child, node);
    if (found != null) return found;
  }
  return null;
}

bool isDescendant(OrbatNode ancestor, OrbatNode candidate) {
  if (identical(ancestor, candidate)) return true;
  for (final child in ancestor.children) {
    if (isDescendant(child, candidate)) return true;
  }
  return false;
}

/// 计算一次拖放：target + mode → newParent/index。
TreeMove planMove({
  required OrbatNode root,
  required OrbatNode node,
  required OrbatNode target,
  required DropMode mode,
}) {
  if (identical(root, node)) {
    throw const TreeEditException('根节点不能拖动');
  }
  if (identical(node, target)) {
    throw const TreeEditException('不能拖到自己身上');
  }
  if (!isDescendant(root, node)) {
    throw const TreeEditException('节点不在当前编制树中');
  }
  final oldParent = parentOf(root, node);
  if (oldParent == null) {
    throw const TreeEditException('找不到该节点的上级');
  }
  final int oldIndex = oldParent.children.indexWhere((c) => identical(c, node));
  if (oldIndex < 0) {
    throw const TreeEditException('节点的上级索引异常');
  }

  OrbatNode newParent;
  int newIndex;
  if (mode == DropMode.child) {
    if (isDescendant(node, target)) {
      throw const TreeEditException('不能移动到自己的下级里');
    }
    newParent = target;
    newIndex = target.children.length;
  } else {
    newParent = parentOf(root, target) ??
        (throw const TreeEditException('目标节点是根，不能作同辈插入'));
    if (identical(newParent, node) || isDescendant(node, newParent)) {
      throw const TreeEditException('不能移动到自己的下级里');
    }
    final int targetIndex =
        newParent.children.indexWhere((c) => identical(c, target));
    if (targetIndex < 0) {
      throw const TreeEditException('目标节点的上级索引异常');
    }
    newIndex = mode == DropMode.before ? targetIndex : targetIndex + 1;
  }

  return TreeMove(
    root: root,
    node: node,
    oldParent: oldParent,
    oldIndex: oldIndex,
    newParent: newParent,
    newIndex: newIndex,
  );
}

/// 从根开始的路径（与 TreeView 一致：根为「根」，子为 `父/子名`）。
String pathOf(OrbatNode root, OrbatNode node) {
  if (identical(root, node)) return '根';
  String? walk(OrbatNode current, String prefix) {
    for (final child in current.children) {
      final p = '$prefix/${escapePathSeg(child.uniqueDesignation)}';
      if (identical(child, node)) return p;
      final found = walk(child, p);
      if (found != null) return found;
    }
    return null;
  }

  return walk(root, '根') ?? '';
}
