import 'package:material_ui/material_ui.dart';

class StableViewport extends StatelessWidget {
  const StableViewport({super.key, required this.delay, required this.builder});
  final Duration delay;
  final LayoutWidgetBuilder builder;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: builder);
}
