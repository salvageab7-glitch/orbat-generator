import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:graphview/graphview.dart';

void main() {
  testWidgets('graphview tap', (tester) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    var tapped = false;
    final graph = Graph()..isTree = true;
    graph.addEdge(Node.Id(1), Node.Id(2));
    final config = BuchheimWalkerConfiguration();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 800,
          height: 600,
          child: GraphView.builder(
            graph: graph,
            algorithm:
                BuchheimWalkerAlgorithm(config, TreeEdgeRenderer(config)),
            builder: (node) => GestureDetector(
              onTap: () => tapped = true,
              child: Container(
                width: 60,
                height: 30,
                color: Colors.white,
                child: Text('N${node.key?.value}'),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('N1'));
    await tester.pump();
    expect(tapped, isTrue);
  });
}
