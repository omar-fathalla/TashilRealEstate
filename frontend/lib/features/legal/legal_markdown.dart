import 'package:flutter/material.dart';

/// TAQ-344: a tiny renderer for the reviewed privacy policy and terms (`docs/legal/*.md`).
///
/// Only the markdown those texts use is supported: `# ` title, `## ` heading, `- ` and `  - `
/// bullets, `**bold**`, and plain paragraphs. No links, tables or HTML, so a text can never inject
/// a widget or a URL by accident.
enum LegalBlockKind { title, heading, paragraph, bullet, subBullet }

class LegalBlock {
  final LegalBlockKind kind;
  final String text;

  const LegalBlock(this.kind, this.text);

  @override
  bool operator ==(Object other) => other is LegalBlock && other.kind == kind && other.text == text;

  @override
  int get hashCode => Object.hash(kind, text);

  @override
  String toString() => '${kind.name}:$text';
}

List<LegalBlock> parseLegalMarkdown(String source) {
  final blocks = <LegalBlock>[];
  for (final raw in source.replaceAll('\r\n', '\n').split('\n')) {
    final line = raw.trimRight();
    if (line.trim().isEmpty) continue;
    if (line.startsWith('# ')) {
      blocks.add(LegalBlock(LegalBlockKind.title, line.substring(2).trim()));
    } else if (line.startsWith('## ')) {
      blocks.add(LegalBlock(LegalBlockKind.heading, line.substring(3).trim()));
    } else if (line.startsWith('  - ')) {
      blocks.add(LegalBlock(LegalBlockKind.subBullet, line.substring(4).trim()));
    } else if (line.startsWith('- ')) {
      blocks.add(LegalBlock(LegalBlockKind.bullet, line.substring(2).trim()));
    } else {
      blocks.add(LegalBlock(LegalBlockKind.paragraph, line.trim()));
    }
  }
  return blocks;
}

/// Splits `**bold**` runs out of [text]. An odd number of `**` leaves the rest plain.
List<InlineSpan> legalSpans(String text, TextStyle? base) {
  final parts = text.split('**');
  final spans = <InlineSpan>[];
  for (var i = 0; i < parts.length; i++) {
    if (parts[i].isEmpty) continue;
    final bold = i.isOdd && i < parts.length - 1;
    final value = i.isOdd && !bold ? '**${parts[i]}' : parts[i];
    spans.add(TextSpan(text: value, style: bold ? base?.copyWith(fontWeight: FontWeight.bold) : base));
  }
  return spans;
}

class LegalTextView extends StatelessWidget {
  final String source;

  /// The page shows its own localized title, so the page passes alse to skip the text's own.
  final bool showTitle;

  const LegalTextView({super.key, required this.source, this.showTitle = true});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final body = theme.textTheme.bodyLarge?.copyWith(height: 1.6);
    final children = <Widget>[];
    for (final block in parseLegalMarkdown(source)) {
      switch (block.kind) {
        case LegalBlockKind.title:
          if (!showTitle) continue;
          children.add(Semantics(
            header: true,
            child: Text(block.text, style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
          ));
          children.add(const SizedBox(height: 8));
        case LegalBlockKind.heading:
          children.add(const SizedBox(height: 20));
          children.add(Semantics(
            header: true,
            child: Text(block.text, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
          ));
          children.add(const SizedBox(height: 8));
        case LegalBlockKind.paragraph:
          children.add(Padding(
            padding: const EdgeInsetsDirectional.only(bottom: 8),
            child: Text.rich(TextSpan(children: legalSpans(block.text, body))),
          ));
        case LegalBlockKind.bullet:
        case LegalBlockKind.subBullet:
          final indent = block.kind == LegalBlockKind.subBullet ? 40.0 : 16.0;
          children.add(Padding(
            padding: EdgeInsetsDirectional.only(start: indent, bottom: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('•  ', style: body),
                Expanded(child: Text.rich(TextSpan(children: legalSpans(block.text, body)))),
              ],
            ),
          ));
      }
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
  }
}
