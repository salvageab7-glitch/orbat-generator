import 'tree_edit.dart';

/// 结构编辑的撤销/重做栈（011 P2 / 015）。上限 50 步，存可逆的 TreeEdit（移动/新增/删除）。
class EditHistory {
  static const int maxSteps = 50;
  final List<TreeEdit> _undo = <TreeEdit>[];
  final List<TreeEdit> _redo = <TreeEdit>[];

  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;
  int get depth => _undo.length;

  void push(TreeEdit move) {
    _undo.add(move);
    if (_undo.length > maxSteps) {
      _undo.removeAt(0);
    }
    _redo.clear();
  }

  TreeEdit? undo() {
    if (_undo.isEmpty) return null;
    final TreeEdit move = _undo.removeLast();
    move.revert();
    _redo.add(move);
    return move;
  }

  TreeEdit? redo() {
    if (_redo.isEmpty) return null;
    final TreeEdit move = _redo.removeLast();
    move.apply();
    _undo.add(move);
    return move;
  }

  void clear() {
    _undo.clear();
    _redo.clear();
  }
}
