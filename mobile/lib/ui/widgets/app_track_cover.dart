import 'package:material_ui/material_ui.dart';
import 'package:music_room/ui/theme/tokens.dart';

class AppTrackCover extends StatelessWidget {
  const AppTrackCover({super.key, this.imageUrl, this.iconSize = 50});

  final String? imageUrl;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    final Widget loadingCover = SizedBox.expand(
      child: ColoredBox(
        color: cs.surface,
        child: Icon(
          Icons.music_note_outlined,
          color: cs.onSurfaceVariant,
          size: iconSize,
        ),
      ),
    );

    return AspectRatio(
      aspectRatio: 1,
      child: ClipRRect(
        borderRadius: .circular(Radi.card),
        child: imageUrl != null
            ? Image.network(
                imageUrl!,
                fit: BoxFit.cover,
                loadingBuilder: (context, child, loadingProgress) =>
                    loadingProgress == null ? child : loadingCover,
                errorBuilder: (context, error, stackTrace) => loadingCover,
              )
            : loadingCover,
      ),
    );
  }
}
