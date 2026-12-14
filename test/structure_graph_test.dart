/// 011 P2：结构图拖拽交互的 widget 测试。
///
/// 运行：`flutter test test\structure_graph_test.dart`
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../lib/core/orbat.dart';
import '../lib/core/tree_edit.dart';
import '../lib/ui/structure_graph.dart';

OrbatNode node(String name, [List<OrbatNode>? children]) => OrbatNode(
      uniqueDesignation: name,
      additionalInformation: '',
      sidc: '130310001211000000000000000000',
      children: children,
    );

void main() {
  testWidgets('harness: LongPressDraggable + DragTarget', (tester) async {
    String? accepted;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: Row(children: <Widget>[
            LongPressDraggable<String>(
              data: 'x',
              delay: const Duration(milliseconds: 300),
              feedback: const Text('feedback'),
              child: const Text('drag-me'),
            ),
            DragTarget<String>(
              onAcceptWithDetails: (d) => accepted = d.data,
              builder: (c, a, r) => const SizedBox(
                width: 120,
                height: 60,
                child: Text('drop-here'),
              ),
            ),
          ]),
        ),
      ),
    ));
    await tester.pump();
    final g = await tester.startGesture(tester.getCenter(find.text('drag-me')));
    await tester.pump(const Duration(milliseconds: 400));
    await g.moveTo(tester.getCenter(find.text('drop-here')));
    await tester.pump(const Duration(milliseconds: 100));
    await g.up();
    await tester.pump(const Duration(milliseconds: 100));
    expect(accepted, 'x');
  });
  testWidgets('点击节点会触发 onSelect', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final b = node('B');
    final c = node('C');
    final root = node('根', [b, c]);
    OrbatNode? picked;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SizedBox(width: 1200, height: 900, child: StructureGraphView(root: root, canEdit: true, onSelect: (n, p) => picked = n)))));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 700));
    await tester.tap(find.text('B'), warnIfMissed: false);
    await tester.pump();
    expect(picked?.uniqueDesignation, 'B');
  });

  testWidgets('长按拖动子节点到另一个节点会触发 onMove', (tester) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final b = node('B');
    final c = node('C');
    final root = node('根', [b, c]);

    OrbatNode? movedNode;
    OrbatNode? movedTarget;
    DropMode? movedMode;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 1600,
            height: 1200,
            child: StructureGraphView(
              root: root,
              canEdit: true,
              onMove: (n, t, m) {
                movedNode = n;
                movedTarget = t;
                movedMode = m;
              },
            ),
          ),
        ),
      ),
    );
    // 等布局与自动居中动画稳定（graphview 有动画，避免 pumpAndSettle）。
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 700));

    final Finder from = find.text('B');
    final Finder to = find.text('C');
    expect(from, findsOneWidget);
    expect(to, findsOneWidget);

    final TestGesture gesture = await tester.startGesture(
      tester.getCenter(from),
    );
    await tester.pump(const Duration(milliseconds: 30));
    final Offset fromCenter = tester.getCenter(from);
    final Offset toCenter = tester.getCenter(to);
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.moveTo(fromCenter + const Offset(14, 0));
    await tester.pump(const Duration(milliseconds: 40));
    await gesture.moveTo(toCenter);
    await tester.pump(const Duration(milliseconds: 60));
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 200));

    expect(movedNode, isNotNull);
    expect(movedTarget?.uniqueDesignation, 'C');
    expect(movedMode, isNotNull);
  });
}
