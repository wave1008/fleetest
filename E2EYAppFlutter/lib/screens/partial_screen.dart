import 'package:flutter/material.dart';

import '../tags.dart';
import '../widgets.dart';

class PartialScreen extends StatefulWidget {
  const PartialScreen({super.key});

  @override
  State<PartialScreen> createState() => _PartialScreenState();
}

class _PartialScreenState extends State<PartialScreen> {
  String _result = 'none';

  // 位置は固定値で決め打ち: 固定領域 48 + 先頭の行の上の余白 16 + 行 Q03 までの 3 × (56 + 8)。
  static const _fixedHeight = 48.0;
  static const _rowHeight = 56.0;
  static const _gap = 8.0;
  static const _firstTop = _fixedHeight + 16;
  // 行 Q03 の上端から 24 下(行の中心 = 28 より上。中心はボタンの下になる)。
  static const _coverTop = _firstTop + 3 * (_rowHeight + _gap) + 24;

  @override
  Widget build(BuildContext context) => FtScaffold(
    title: '半分覆われた行',
    body: Stack(
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: _fixedHeight,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: TaggedText(Tags.partialResult, 'partial=$_result'),
                ),
              ),
            ),
            const SizedBox(height: 16),
            for (var i = 0; i < Tags.rowQCount; i++) ...[
              if (i > 0) const SizedBox(height: _gap),
              tagged(
                Tags.rowQ(i),
                SizedBox(
                  height: _rowHeight,
                  child: Card(
                    margin: EdgeInsets.zero,
                    child: InkWell(
                      onTap: () => setState(() => _result = Tags.rowQ(i)),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Text(Tags.rowQLabel(i)),
                        ),
                      ),
                    ),
                  ),
                ),
                button: true,
              ),
            ],
          ],
        ),
        Positioned(
          top: _coverTop,
          left: 16,
          right: 16,
          height: 40,
          child: tagged(
            Tags.btnPartialCover,
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                minimumSize: const Size(double.infinity, 40),
                padding: EdgeInsets.zero,
              ),
              onPressed: () => setState(() => _result = 'cover'),
              child: const Text('覆うボタン'),
            ),
            button: true,
          ),
        ),
      ],
    ),
  );
}
