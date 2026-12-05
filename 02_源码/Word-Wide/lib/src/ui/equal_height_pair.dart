import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Measures natural heights before stretching the two cards. Unlike intrinsic
/// layout, this also supports the LayoutBuilders inside editable usage notes.
class EqualHeightPair extends StatelessWidget {
  const EqualHeightPair({super.key, required this.left, required this.right, this.breakpoint = 780});
  final Widget left, right;
  final double breakpoint;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) =>
    box.maxWidth < breakpoint ? Column(crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [left, const SizedBox(height: 14), right]) : _Pair(children: [left, right]));
}
class _Pair extends MultiChildRenderObjectWidget {
  const _Pair({required super.children});
  @override
  RenderObject createRenderObject(BuildContext context) => _PairBox();
}
class _PairParentData extends ContainerBoxParentData<RenderBox> {}
class _PairBox extends RenderBox with ContainerRenderObjectMixin<RenderBox, _PairParentData>,
    RenderBoxContainerDefaultsMixin<RenderBox, _PairParentData> {
  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _PairParentData) child.parentData = _PairParentData();
  }
  @override
  void performLayout() {
    final width = (constraints.maxWidth - 16) / 2;
    var height = 0.0;
    RenderBox? child = firstChild;
    while (child != null) {
      child.layout(BoxConstraints.tightFor(width: width), parentUsesSize: true);
      height = math.max(height, child.size.height);
      child = childAfter(child);
    }
    var x = 0.0;
    child = firstChild;
    while (child != null) {
      child.layout(BoxConstraints(minWidth: width, maxWidth: width, minHeight: height), parentUsesSize: true);
      (child.parentData! as _PairParentData).offset = Offset(x, 0);
      x += width + 16;
      child = childAfter(child);
    }
    size = constraints.constrain(Size(constraints.maxWidth, height));
  }
  @override
  void paint(PaintingContext context, Offset offset) => defaultPaint(context, offset);
  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
    defaultHitTestChildren(result, position: position);
}
