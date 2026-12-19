import 'package:flutter/material.dart';

import '../tags.dart';
import '../widgets.dart';

class EdgeShelfScreen extends StatefulWidget {
  const EdgeShelfScreen({super.key});

  @override
  State<EdgeShelfScreen> createState() => _EdgeShelfScreenState();
}

class _EdgeShelfScreenState extends State<EdgeShelfScreen> {
  String _result = 'none';

  static const _shelfHeight = 120.0;
  // 開いた直後に棚が一覧の下端へ見える高さ。
  static const _visibleTop = 40.0;
  static const _fillerHeight = 400.0;

  @override
  Widget build(BuildContext context) => FtScaffold(
    title: '下端の棚',
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Align(
            alignment: Alignment.centerLeft,
            child: TaggedText(Tags.edgeShelfResult, 'edge=$_result'),
          ),
        ),
        Expanded(
          // 空きの高さは一覧の実測の高さから決める(固定の高さにしない)。
          child: LayoutBuilder(
            builder: (context, constraints) {
              final spacer = (constraints.maxHeight - _visibleTop).clamp(
                0.0,
                double.infinity,
              );
              return taggedContainer(
                Tags.listEdgeShelf,
                ListView(
                  children: [
                    Semantics(
                      identifier: Tags.edgeSpacer,
                      container: true,
                      child: SizedBox(height: spacer),
                    ),
                    SizedBox(
                      height: _shelfHeight,
                      child: taggedContainer(
                        Tags.edgeShelf,
                        ListView.builder(
                          scrollDirection: Axis.horizontal,
                          itemCount: Tags.edgeCardCount,
                          itemBuilder: (context, i) => Padding(
                            padding: EdgeInsets.only(
                              right: i < Tags.edgeCardCount - 1 ? 8 : 0,
                            ),
                            child: SizedBox(
                              width: 140,
                              height: _shelfHeight,
                              child: tagged(
                                Tags.edgeCard(i),
                                Card(
                                  margin: EdgeInsets.zero,
                                  child: InkWell(
                                    onTap: () => setState(
                                      () => _result = Tags.edgeCard(i),
                                    ),
                                    child: Center(
                                      child: Text(Tags.edgeCardLabel(i)),
                                    ),
                                  ),
                                ),
                                button: true,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: _fillerHeight),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    ),
  );
}
