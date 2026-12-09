import 'package:flutter/material.dart';
import 'package:tashil_real_estate/core/design_system/buttons/tashil_buttons.dart';
import 'package:tashil_real_estate/core/design_system/cards/tashil_cards.dart';
import 'package:tashil_real_estate/core/design_system/dialogs/tashil_dialogs.dart';
import 'package:tashil_real_estate/core/design_system/empty_state/tashil_empty_state.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/core/utils/currency_formatter.dart';
import 'package:tashil_real_estate/features/favorites/favorites_controller.dart';
import 'package:tashil_real_estate/features/public_marketplace/models/property_item.dart';
import 'package:tashil_real_estate/features/public_marketplace/repositories/property_repository.dart';

typedef ListingResolver = PropertyItem? Function(String propertyId);

PropertyItem? _fromMarketplace(String id) => PropertyRepository().getPropertyById(id);

/// The saved listings and a side-by-side compare of 2 or 3 of them (TAQ-249).
class SavedListingsDialog extends StatefulWidget {
  const SavedListingsDialog({super.key, this.controller, this.resolve});

  final FavoritesController? controller;

  /// Finds a listing by id. By default, the listings the marketplace has loaded.
  final ListingResolver? resolve;

  static Future<void> show(BuildContext context, {FavoritesController? controller, ListingResolver? resolve}) {
    final loc = AppLocalizations.of(context);
    return TashilModalDialog.show<void>(
      context: context,
      title: loc.tr('favSavedTitle'),
      icon: Icons.favorite_rounded,
      maxWidth: 720,
      maxHeight: 760,
      child: SavedListingsDialog(controller: controller, resolve: resolve),
    );
  }

  @override
  State<SavedListingsDialog> createState() => _SavedListingsDialogState();
}

class _SavedListingsDialogState extends State<SavedListingsDialog> {
  FavoritesController get _favorites => widget.controller ?? FavoritesController.instance;
  ListingResolver get _resolve => widget.resolve ?? _fromMarketplace;
  final List<String> _selected = [];

  Future<void> _remove(String id) async {
    final loc = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _selected.remove(id));
    try {
      await _favorites.toggle(id);
    } catch (_) {
      messenger?.showSnackBar(SnackBar(content: Text(loc.tr('favSaveFailed')), behavior: SnackBarBehavior.floating));
    }
  }

  void _toggleSelected(String id, bool on) {
    setState(() {
      if (!on) {
        _selected.remove(id);
      } else if (_selected.length < FavoritesController.maxCompare) {
        _selected.add(id);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: _favorites,
      builder: (context, _) {
        final ids = _favorites.ids.toList()..sort();
        _selected.removeWhere((id) => !ids.contains(id));
        final listings = [for (final id in ids) (id, _resolve(id))];
        final comparable = [for (final id in _selected) _resolve(id)].whereType<PropertyItem>().toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!_favorites.savesToAccount)
              Padding(
                padding: const EdgeInsetsDirectional.only(bottom: 12),
                child: Text(
                  loc.tr('favLocalOnlyNote'),
                  key: const Key('fav-local-note'),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                ),
              ),
            Expanded(
              child: listings.isEmpty
                  ? TashilEmptyState(
                      key: const Key('fav-empty'),
                      icon: Icons.favorite_border_rounded,
                      title: loc.tr('favEmptyTitle'),
                      message: loc.tr('favEmptyBody'),
                    )
                  : ListView.separated(
                      itemCount: listings.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (context, i) => _row(loc, listings[i].$1, listings[i].$2),
                    ),
            ),
            if (listings.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(loc.tr('favCompareHint'), style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 8),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TashilButton(
                  key: const Key('fav-compare'),
                  label: '${loc.tr('favCompare')} (${comparable.length})',
                  icon: Icons.compare_arrows_rounded,
                  onPressed: comparable.length >= 2 ? () => CompareListingsDialog.show(context, comparable) : null,
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _row(AppLocalizations loc, String id, PropertyItem? p) {
    final theme = Theme.of(context);
    final lang = Localizations.localeOf(context).languageCode;
    final selected = _selected.contains(id);
    final full = !selected && _selected.length >= FavoritesController.maxCompare;
    return TashilCard.outlined(
      key: Key('fav-row-$id'),
      padding: const EdgeInsetsDirectional.symmetric(horizontal: 8, vertical: 6),
      child: Row(
        children: [
          Checkbox(
            key: Key('fav-select-$id'),
            value: selected,
            onChanged: p == null || full ? null : (v) => _toggleSelected(id, v == true),
          ),
          Expanded(
            child: p == null
                ? Text(loc.tr('favUnavailable'), style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant))
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(p.getTitle(lang), maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall),
                      Text(
                        '${p.getLocation(lang)} · ${_price(loc, p, lang)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
          ),
          IconButton(
            key: Key('fav-remove-$id'),
            tooltip: loc.tr('favRemove'),
            icon: const Icon(Icons.favorite_rounded, color: Colors.red),
            onPressed: () => _remove(id),
          ),
        ],
      ),
    );
  }
}

String _price(AppLocalizations loc, PropertyItem p, String lang) =>
    '${CurrencyFormatter.formatAmount(p.pricePerMonth, langCode: lang)} ${p.currencyCode == 'AED' ? loc.tr('currency_ae') : loc.tr('currency_eg')} / ${loc.tr('perMonth')}';

/// The font size (from [base], down to 10) at which the longest word of [text] fits [maxWidth].
/// Words split at spaces and after a hyphen. Returns the base size when it already fits.
@visibleForTesting
double compareFontSizeFor(String text, TextStyle? base, double maxWidth, TextDirection direction,
    {TextScaler textScaler = TextScaler.noScaling}) {
  final start = base?.fontSize ?? 14.0;
  final words = compareTitleParts(text).map((w) => w.trimRight()).toList();
  if (words.isEmpty || maxWidth <= 0) return start;
  for (var size = start; size > compareMinFontSize; size -= 0.5) {
    if (_wordWidth(words, base, size, direction, textScaler) <= maxWidth) return size;
  }
  return compareMinFontSize;
}

/// TAQ-419: the smallest text size in the compare sheet.
const double compareMinFontSize = 10;

/// TAQ-419: the pieces a compare cell may be broken into: at spaces and after a hyphen, never inside
/// a piece. A piece that was followed by a space keeps one trailing space.
@visibleForTesting
List<String> compareTitleParts(String text) {
  final parts = <String>[];
  final tokens = text.trim().split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
  for (var t = 0; t < tokens.length; t++) {
    final pieces = RegExp(r'[^\-]+-*|-+').allMatches(tokens[t]).map((m) => m.group(0)!).toList();
    for (var i = 0; i < pieces.length; i++) {
      final last = i == pieces.length - 1;
      parts.add(last && t < tokens.length - 1 ? '${pieces[i]} ' : pieces[i]);
    }
  }
  return parts;
}

/// How a compare cell is drawn (TAQ-419).
enum CompareCellMode {
  /// Plain text: every space-separated word fits whole, so the normal line breaking is safe.
  text,

  /// Line breaks only at the pieces: a word like "RETEST15-3fb1" is too wide, and Flutter's line
  /// breaker (Unicode rules) will not break after a hyphen before a digit, so the pieces are laid out
  /// one by one instead.
  pieces,

  /// A piece is still too wide at the smallest size: it is shortened with "…" and the full text is
  /// shown on long-press (tooltip). A piece is never split.
  ellipsis,
}

/// The size and mode for [text] in a cell [maxWidth] wide (TAQ-412, TAQ-419).
@visibleForTesting
(CompareCellMode, double) compareCellLayout(String text, TextStyle? base, double maxWidth, TextDirection direction,
    {TextScaler textScaler = TextScaler.noScaling}) {
  final start = base?.fontSize ?? 14.0;
  final words = text.trim().split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
  if (words.isEmpty || maxWidth <= 0) return (CompareCellMode.text, start);
  for (var size = start; size >= compareMinFontSize; size -= 0.5) {
    if (_wordWidth(words, base, size, direction, textScaler) <= maxWidth) return (CompareCellMode.text, size);
  }
  final size = compareFontSizeFor(text, base, maxWidth, direction, textScaler: textScaler);
  final pieces = compareTitleParts(text).map((w) => w.trimRight()).toList();
  if (_wordWidth(pieces, base, size, direction, textScaler) <= maxWidth) return (CompareCellMode.pieces, size);
  return (CompareCellMode.ellipsis, compareMinFontSize);
}

double _wordWidth(List<String> words, TextStyle? base, double size, TextDirection direction, TextScaler textScaler) {
  var widest = 0.0;
  for (final w in words) {
    final tp = TextPainter(
      text: TextSpan(text: w, style: base?.copyWith(fontSize: size)),
      textDirection: direction,
      textScaler: textScaler,
    )..layout();
    if (tp.width > widest) widest = tp.width;
    tp.dispose();
  }
  return widest;
}

final RegExp _rtlLetters = RegExp(r'[\u0590-\u08FF]');

/// Two or three listings side by side: price, place, type, rooms, area, furnishing and agency.
class CompareListingsDialog extends StatelessWidget {
  const CompareListingsDialog({super.key, required this.listings});

  final List<PropertyItem> listings;

  static Future<void> show(BuildContext context, List<PropertyItem> listings) {
    final loc = AppLocalizations.of(context);
    return TashilModalDialog.show<void>(
      context: context,
      title: loc.tr('favCompareTitle'),
      icon: Icons.compare_arrows_rounded,
      maxWidth: 900,
      child: CompareListingsDialog(listings: listings.take(FavoritesController.maxCompare).toList()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final lang = Localizations.localeOf(context).languageCode;
    final rows = <(String, String Function(PropertyItem))>[
      ('favRowPrice', (p) => _price(loc, p, lang)),
      ('favRowLocation', (p) => p.getLocation(lang)),
      ('favRowType', (p) => loc.tr('type_${p.propertyTypeCode}')),
      ('bedrooms', (p) => '${p.bedrooms}'),
      ('bathrooms', (p) => '${p.bathrooms}'),
      ('favRowArea', (p) => '${p.areaSqM.toInt()} ${loc.tr('sqm')}'),
      ('favRowFurnishing', (p) => p.isFurnished ? loc.tr('furnished') : loc.tr('unfurnished')),
      ('favRowAgency', (p) => p.getAgencyName(lang).isEmpty ? '—' : p.getAgencyName(lang)),
    ];
    // TAQ-412: the text is shrunk (never below 10) until its longest word fits the column, so a word
    // is not cut in the middle ("Apartmen|t") in a narrow EN/HI column. Only a word that still does
    // not fit at the smallest size wraps.
    // TAQ-419: lines break only at spaces and after a hyphen, never inside a piece; a piece that is
    // still too wide at 10 sp is shortened with "…" and the full text shows on long-press.
    Widget cell(String text, double width, {bool header = false, Key? key}) {
      final base = header ? theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold) : theme.textTheme.bodyMedium;
      final inner = width - 12;
      final direction = Directionality.of(context);
      final scaler = MediaQuery.textScalerOf(context);
      final (mode, size) = compareCellLayout(text, base, inner, direction, textScaler: scaler);
      final style = base?.copyWith(fontSize: size);
      // TAQ-426 / TAQ-434: a Latin-only title (no Arabic letters) in the RTL sheet.
      final latinInRtl = direction == TextDirection.rtl && !_rtlLetters.hasMatch(text);
      final Widget child;
      if (mode == CompareCellMode.text) {
        // TAQ-434: lines of a Latin title end at the column's start edge (the right in RTL), like the Arabic cells.
        child = Text(text, key: key, style: style, textAlign: latinInRtl ? TextAlign.right : null);
      } else {
        // The pieces keep the text's own reading order (a Latin title stays left to right in Arabic).
        final pieces = Wrap(
          key: key,
          textDirection: _rtlLetters.hasMatch(text) ? TextDirection.rtl : TextDirection.ltr,
          alignment: latinInRtl ? WrapAlignment.end : WrapAlignment.start,
          children: [
            for (final part in compareTitleParts(text))
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: inner),
                child: Text(part, maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis, style: style),
              ),
          ],
        );
        child = mode == CompareCellMode.ellipsis
            ? Tooltip(message: text, triggerMode: TooltipTriggerMode.longPress, child: pieces)
            : pieces;
      }
      // TAQ-426: a Latin-only title (no Arabic letters) keeps its own left-to-right order in the RTL
      // sheet. Each part is its own paragraph, and a trailing "-" or space would otherwise take the
      // sheet's right-to-left direction ("-QA", "c808 S23p"). TAQ-434: it also sits at the column's start edge (the right in RTL), each line ending there like the Arabic cells.
      return Padding(
        padding: const EdgeInsetsDirectional.symmetric(horizontal: 6, vertical: 10),
        child: latinInRtl
            ? Align(
                alignment: AlignmentDirectional.centerStart,
                child: Directionality(textDirection: TextDirection.ltr, child: child),
              )
            : child,
      );
    }
    // TAQ-399: every listing column gets an equal share of the width and its text wraps, so no
    // column is cut at an edge in RTL. Only a very narrow screen falls back to scrolling sideways.
    // TAQ-399 (Retest 15 LOW-O): the label column and the minimum column are narrow enough that 2 and
    // 3 listings both fit a phone dialog (304 dp inside the dialog on a 360 dp screen) with no sideways scroll.
    const minColumn = 72.0;
    return LayoutBuilder(builder: (context, constraints) {
      final available = constraints.maxWidth.isFinite ? constraints.maxWidth : 110.0 + 140.0 * listings.length;
      final labelWidth = (available * 0.26).clamp(64.0, 110.0);
      final column = ((available - labelWidth) / listings.length).clamp(minColumn, 400.0);
      final listingWidth = column;
      final table = Table(
        key: const Key('fav-compare-table'),
        defaultColumnWidth: FixedColumnWidth(column),
        columnWidths: {0: FixedColumnWidth(labelWidth)},
        border: TableBorder(horizontalInside: BorderSide(color: theme.colorScheme.outlineVariant)),
        children: [
          TableRow(children: [
            cell('', labelWidth),
            for (final p in listings) cell(p.getTitle(lang), listingWidth, header: true, key: Key('fav-compare-col-${p.id}')),
          ]),
          for (final (label, value) in rows)
            TableRow(children: [
              cell(loc.tr(label), labelWidth, header: true),
              for (final p in listings) cell(value(p), listingWidth),
            ]),
        ],
      );
      final fits = labelWidth + column * listings.length <= available + 0.5;
      return SingleChildScrollView(
        child: fits ? table : SingleChildScrollView(scrollDirection: Axis.horizontal, child: table),
      );
    });
  }
}

/// "Saved (n)" on the marketplace; opens [SavedListingsDialog]. Hidden while nothing is saved.
class SavedListingsButton extends StatelessWidget {
  const SavedListingsButton({super.key, this.controller});

  final FavoritesController? controller;

  @override
  Widget build(BuildContext context) {
    final favorites = controller ?? FavoritesController.instance;
    // TAQ-411: also rebuild when the app language changes (AppLocalizations.of does not listen), so the
    // label is never stale after a switch in Settings.
    return ListenableBuilder(
      listenable: Listenable.merge([favorites, LocaleController.currentLocale]),
      builder: (context, _) {
        if (favorites.count == 0) return const SizedBox.shrink();
        final loc = AppLocalizations.of(context);
        return TashilButton.tonal(
          key: const Key('fav-open-saved'),
          label: '${loc.tr('favSavedButton')} (${favorites.count})',
          icon: Icons.favorite_rounded,
          onPressed: () => SavedListingsDialog.show(context, controller: controller),
        );
      },
    );
  }
}
