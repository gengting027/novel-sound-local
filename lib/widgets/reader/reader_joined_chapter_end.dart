import 'package:material_ui/material_ui.dart';

/// Divider that closes one chapter inside the joined scroll.
class ReaderJoinedChapterEnd extends StatelessWidget {
  const ReaderJoinedChapterEnd({super.key});

  /// Fixed extent so the sliver's measured height and the painted row agree at
  /// any accessibility text scale.
  static const double height = 56;

  @override
  Widget build(BuildContext context) => const Column(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      Row(
        children: [
          Expanded(child: Divider()),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: Text('本章完', style: TextStyle(fontSize: 12, height: 1.4)),
          ),
          Expanded(child: Divider()),
        ],
      ),
    ],
  );
}
