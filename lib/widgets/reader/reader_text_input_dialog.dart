import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../home/home_design.dart';

/// Keeps dialog-scoped resources (text controllers) alive until the dialog
/// subtree has fully unmounted. `showDialog`'s future completes as soon as the
/// pop starts while the exit animation is still playing, so a controller
/// disposed from the caller side is still held by the mounted TextField, and
/// the unmount pass then trips framework assertions (`_dependents.isEmpty`)
/// on desktop IME paths.
class ReaderDialogHost extends StatefulWidget {
  const ReaderDialogHost({
    super.key,
    required this.builder,
    required this.onDispose,
  });

  /// Rebuilt whenever [State.setState] is called, like a [StatefulBuilder];
  /// the second argument is that setState (validation errors and such).
  final Widget Function(BuildContext context, StateSetter setState) builder;

  /// Called from [State.dispose], after every descendant (TextField included)
  /// has unmounted.
  final VoidCallback onDispose;

  @override
  State<ReaderDialogHost> createState() => _ReaderDialogHostState();
}

class _ReaderDialogHostState extends State<ReaderDialogHost> {
  @override
  void dispose() {
    widget.onDispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, setState);
}

Future<String?> showReaderTextInputDialog(
  BuildContext context, {
  required String title,
  String? hint,
  String initial = '',
  int maxLines = 3,
}) async {
  final controller = TextEditingController(text: initial);
  final palette = HomePalette.of(context);
  // showDialog's future resolves the moment the pop starts, while the exit
  // animation is still playing; resolve only after the host unmounts so the
  // caller's follow-up work stays out of the animation frames.
  final removed = Completer<void>();
  final result = await showDialog<String>(
    context: context,
    builder: (context) => ReaderDialogHost(
      onDispose: () {
        controller.dispose();
        removed.complete();
      },
      builder: (dialogContext, setState) => AlertDialog(
        backgroundColor: palette.surface,
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: maxLines,
          decoration: InputDecoration(hintText: hint),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(dialogContext, controller.text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    ),
  );
  await removed.future;
  return result;
}
