import 'package:flutter/material.dart';
import '../document/notebook.dart';
import '../ui/app_theme.dart';
import 'pen_favorites.dart';
import 'shape_tools.dart';

class AdvancedToolbar extends StatelessWidget {
  const AdvancedToolbar({
    super.key,
    required this.shape,
    required this.onShape,
    required this.onImage,
    this.pattern,
    this.onPattern,
    this.chatIcon,
    this.onChat,
    required this.favorites,
    required this.onFavorite,
    required this.onSaveFavorite,
    required this.onRemoveFavorite,
    required this.onTemplates,
    required this.onSearch,
    required this.onAudio,
    required this.onStudy,
    required this.reading,
    required this.onOpenMenu,
  });
  final ShapeKind? shape;
  final ValueChanged<ShapeKind?> onShape;
  final bool reading;
  final PaperPattern? pattern;
  final ValueChanged<PaperPattern>? onPattern;
  final Widget? chatIcon;
  final VoidCallback? onChat;
  final VoidCallback onStudy;
  final VoidCallback? onImage, onSaveFavorite, onTemplates, onSearch, onAudio;
  final VoidCallback onOpenMenu;
  final List<PenFavorite> favorites;
  final ValueChanged<PenFavorite> onFavorite;
  final ValueChanged<String>? onRemoveFavorite;
  Widget _content(
    BuildContext context, {
    required String label,
    required Widget icon,
    bool enabled = true,
  }) {
    final theme = Theme.of(context);
    final color = enabled
        ? theme.colorScheme.onSurface
        : theme.colorScheme.onSurface.withValues(alpha: .38);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 48,
          height: 48,
          child: Center(
            child: IconTheme(
              data: IconThemeData(color: color, size: 24),
              child: icon,
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          textAlign: TextAlign.center,
          style: theme.textTheme.labelMedium?.copyWith(color: color),
        ),
      ],
    );
  }

  Widget _action(
    BuildContext context, {
    required String label,
    required String tooltip,
    required Widget icon,
    required VoidCallback? onPressed,
  }) => SizedBox(
    width: 96,
    child: Tooltip(
      message: tooltip,
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.all(4),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: _content(
          context,
          label: label,
          icon: icon,
          enabled: onPressed != null,
        ),
      ),
    ),
  );

  Widget _menu<T>(
    BuildContext context, {
    required String label,
    required String tooltip,
    required Widget icon,
    required ValueChanged<T> onSelected,
    required PopupMenuItemBuilder<T> itemBuilder,
    T? initialValue,
    bool selected = false,
  }) => SizedBox(
    width: 96,
    child: Semantics(
      selected: selected,
      child: PopupMenuButton<T>(
        onOpened: onOpenMenu,
        onCanceled: onOpenMenu,
        tooltip: tooltip,
        onSelected: onSelected,
        itemBuilder: itemBuilder,
        initialValue: initialValue,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: selected
                ? Theme.of(context).colorScheme.secondaryContainer
                : null,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: _content(context, label: label, icon: icon),
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        if (!reading) ...[
          _menu<String>(
            context,
            label: 'Formas',
            tooltip: 'Formas',
            icon: Icon(
              shape == null ? Icons.category_outlined : Icons.category,
            ),
            selected: shape != null,
            onSelected: (value) => onShape(
              value == 'free' ? null : ShapeKind.values.byName(value),
            ),
            itemBuilder: (_) => [
              const PopupMenuItem(
                value: 'free',
                child: Text('Trazo libre · mantener para formar'),
              ),
              const PopupMenuItem(value: 'line', child: Text('Línea')),
              const PopupMenuItem(
                value: 'rectangle',
                child: Text('Rectángulo'),
              ),
              const PopupMenuItem(value: 'ellipse', child: Text('Elipse')),
            ],
          ),
          _action(
            context,
            label: 'Imagen',
            tooltip: 'Insertar imagen',
            icon: const Icon(Icons.image_outlined),
            onPressed: onImage,
          ),
          _menu<String>(
            context,
            label: 'Lápices',
            tooltip: 'Lápices favoritos',
            icon: const Icon(Icons.star_outline),
            onSelected: (id) {
              if (id == 'save') {
                onSaveFavorite?.call();
                return;
              }
              onFavorite(favorites.firstWhere((f) => f.id == id));
            },
            itemBuilder: (_) => [
              for (final f in favorites)
                PopupMenuItem(
                  value: f.id,
                  child: Row(
                    children: [
                      Icon(Icons.edit, color: Color(f.argb), size: 18),
                      const SizedBox(width: 10),
                      Expanded(child: Text('${f.name} · ${f.width} pt')),
                      if (onRemoveFavorite != null)
                        IconButton(
                          tooltip: 'Quitar favorito',
                          constraints: const BoxConstraints(
                            minWidth: 48,
                            minHeight: 48,
                          ),
                          onPressed: () {
                            Navigator.pop(context);
                            onRemoveFavorite!(f.id);
                          },
                          icon: const Icon(Icons.close, size: 18),
                        ),
                    ],
                  ),
                ),
              if (onSaveFavorite != null)
                const PopupMenuItem(
                  value: 'save',
                  child: Text('Guardar lápiz actual…'),
                ),
            ],
          ),
          _action(
            context,
            label: 'Plantillas',
            tooltip: 'Plantillas y portadas',
            icon: const Icon(Icons.style_outlined),
            onPressed: onTemplates,
          ),
          if (pattern != null && onPattern != null)
            _menu<PaperPattern>(
              context,
              label: 'Tipo de hoja',
              tooltip: 'Tipo de hoja',
              icon: const Icon(Icons.description_outlined),
              initialValue: pattern,
              onSelected: onPattern!,
              itemBuilder: (_) => [
                for (final paper in PaperPattern.values)
                  PopupMenuItem(
                    value: paper,
                    child: Text(paperLabel(paper.index)),
                  ),
              ],
            ),
        ],
        _action(
          context,
          label: 'Buscar',
          tooltip: 'Buscar en apunte',
          icon: const Icon(Icons.search),
          onPressed: onSearch,
        ),
        _action(
          context,
          label: 'Audio',
          tooltip: 'Audio de clase',
          icon: const Icon(Icons.mic_none),
          onPressed: onAudio,
        ),
        _action(
          context,
          label: 'Tarjetas',
          tooltip: 'Tarjetas de estudio',
          icon: const Icon(Icons.school_outlined),
          onPressed: onStudy,
        ),
        if (onChat != null)
          _action(
            context,
            label: 'ChatGPT',
            tooltip: 'ChatGPT',
            icon: chatIcon ?? const Icon(Icons.chat_bubble_outline),
            onPressed: onChat,
          ),
      ],
    ),
  );
}
