import 'dart:ui' show CheckedState, Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// What a focusable element is, for a screen reader: at least one of these flags or roles.
String? _role(SemanticsData data) {
  final flags = data.flagsCollection;
  if (flags.isButton) return 'button';
  if (flags.isLink) return 'link';
  if (flags.isToggled != Tristate.none) return 'toggle';
  if (flags.isChecked != CheckedState.none) return 'checkbox';
  if (flags.isSlider) return 'slider';
  if (flags.isTextField) return 'text field';
  if (flags.isImage) return 'image';
  if (flags.isHeader) return 'header';
  if (data.role != SemanticsRole.none) return data.role.name;
  return null;
}

/// What is wrong with one focusable node, or null.
String? _defect(SemanticsData data) {
  if (data.label.trim().isEmpty) return 'no label';
  final role = _role(data);
  if (role == null) return 'no role';
  if (role == 'slider' && data.value.trim().isEmpty) {
    return 'a slider without value';
  }
  return null;
}

/// The node a screen reader reads for [renderObject]: the closest one above it, or the node it is
/// merged into. Null when it is outside the semantics tree.
SemanticsNode? _readNode(RenderObject renderObject) {
  RenderObject? current = renderObject;
  while (current != null && current.debugSemantics == null) {
    current = current.parent;
  }
  var node = current?.debugSemantics;
  while (node != null && node.isMergedIntoParent) {
    node = node.parent;
  }
  return node;
}

String _describe(SemanticsNode node) =>
    '« ${node.getSemanticsData().label} » ${node.rect} (node ${node.id})';

/// Fails on any element of the screen, as it is now, that a screen reader could not read or place:
///
/// - a focusable semantics node with no label, no role (button, link, toggle, checkbox, slider, text
///   field, image, header) or, for a slider, no value;
/// - a focus node the keys can reach whose semantics are not focusable: the screen reader does not
///   follow the focus there;
/// - two nodes flagged as focused: the screen reader follows the one flagged;
/// - a dialog announced « Alert », the default of [AlertDialog], not by its title;
/// - a heading merged with the texts around it (a title read « Spring 1:05 80 % »): it needs
///   `container: true`;
/// - a heading without level, or a screen (or a dialog) without a title of level 1 (ui-spec 10:
///   screen title level 1, section titles level 2).
///
/// The semantics must be on ([WidgetTester.ensureSemantics]). The states a screen needs (`selected` on
/// the open menu entry, `toggled` on a switch) are checked by its own tests, with `isSemantics`.
void expectReadableFocus(WidgetTester tester) {
  final defects = <String>[];
  var focused = 0;
  var focusable = 0;
  var titles = 0;
  void visit(SemanticsNode node) {
    // A node merged into its parent is read with it: the parent carries its label and flags.
    if (!node.isMergedIntoParent && !node.isInvisible) {
      final data = node.getSemanticsData();
      if (data.flagsCollection.namesRoute && data.label == 'Alert') {
        defects.add('a dialog named « Alert »: give it its title');
      }
      if (data.flagsCollection.isHeader) {
        if (data.headingLevel == 0) {
          defects.add('a heading without level: ${_describe(node)}');
        }
        if (data.label.contains('\n')) {
          defects.add('a heading read with other texts: ${_describe(node)}');
        }
        if (data.headingLevel == 1) titles++;
      }
      if (data.flagsCollection.isFocused != Tristate.none) {
        focusable++;
        if (data.flagsCollection.isFocused == Tristate.isTrue) focused++;
        final defect = _defect(data);
        if (defect != null) defects.add('$defect: ${_describe(node)}');
      }
    }
    node.visitChildren((child) {
      visit(child);
      return true;
    });
  }

  void visitOwner(PipelineOwner owner) {
    final root = owner.semanticsOwner?.rootSemanticsNode;
    if (root != null) visit(root);
    owner.visitChildren(visitOwner);
  }

  visitOwner(tester.binding.rootPipelineOwner);

  // The focus side: what the arrows and Tab can reach on the page or the dialog on top.
  for (final focusNode
      in FocusManager.instance.rootScope.traversalDescendants) {
    final context = focusNode.context;
    if (focusNode is FocusScopeNode || context == null || !context.mounted) {
      continue;
    }
    if (ModalRoute.of(context)?.isCurrent == false) continue;
    final renderObject = context.findRenderObject();
    if (renderObject == null || !renderObject.attached) continue;
    final node = _readNode(renderObject);
    if (node == null) continue;
    final flags = node.getSemanticsData().flagsCollection;
    if (flags.isFocused == Tristate.none) {
      defects.add(
        'focus node « ${focusNode.debugLabel} » read as a node that is not focusable: '
        '${_describe(node)}',
      );
    }
  }

  expect(
    focusable,
    greaterThan(0),
    reason: 'no focusable element: are the semantics on?',
  );
  if (titles == 0) defects.add('no title: no heading of level 1');
  if (defects.isNotEmpty) {
    fail(
      'elements a screen reader cannot read:\n${defects.toSet().join('\n')}',
    );
  }
  expect(
    focused,
    lessThanOrEqualTo(1),
    reason: 'more than one element flagged as focused',
  );
}
