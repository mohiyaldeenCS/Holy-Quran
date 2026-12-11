import 'package:flutter/material.dart' hide Icon, IconButton, Switch, TabBar;

import 'package:holyquran/domain/models/reading_theme.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/ui/core/gallery/gallery_samples.dart';
import 'package:holyquran/ui/core/gallery/gallery_section.dart';
import 'package:holyquran/ui/core/gallery/sections/audio_gallery.dart';
import 'package:holyquran/ui/core/gallery/sections/controls_gallery.dart';
import 'package:holyquran/ui/core/gallery/sections/home_share_gallery.dart';
import 'package:holyquran/ui/core/gallery/sections/mushaf_gallery.dart';
import 'package:holyquran/ui/core/gallery/sections/resources_gallery.dart';
import 'package:holyquran/ui/core/gallery/sections/study_search_gallery.dart';
import 'package:holyquran/ui/core/theme/app_theme.dart';
import 'package:holyquran/ui/core/theme/ramps.g.dart';
import 'package:holyquran/ui/core/theme/theme_context.dart';
import 'package:holyquran/ui/core/theme/tokens.g.dart';
import 'package:holyquran/ui/core/widgets/ayah_marker.dart';
import 'package:holyquran/ui/core/widgets/button.dart';
import 'package:holyquran/ui/core/widgets/icon.dart';
import 'package:holyquran/ui/core/widgets/icon_button.dart';
import 'package:holyquran/ui/core/widgets/icon_paths.g.dart';
import 'package:holyquran/ui/core/widgets/level_switch.dart';
import 'package:holyquran/ui/core/widgets/lockup.dart';
import 'package:holyquran/ui/core/widgets/mark.dart';
import 'package:holyquran/ui/core/widgets/quran_font.dart';
import 'package:holyquran/ui/core/widgets/quran_text.dart';
import 'package:holyquran/ui/core/widgets/surah_header.dart';
import 'package:holyquran/ui/core/widgets/switch.dart';
import 'package:holyquran/ui/core/widgets/tab_bar.dart';

// The sample sizes of the identity's previews, which show the Mark's stroke
// steps and the components at their drawn sizes.
// Mark/preview.html: the paper marks, the emerald mark and the mono mark.
const List<double> _markSizes = [120, 64, 32, 24];
const double _markOnEmeraldSize = 104;
const double _markMonoSize = 64;
// Lockup/preview.html: the horizontal lockups; the stacked one is the default.
const double _lockupSize = 56;
// Icon/preview.html: every icon at 28.
const double _iconSampleSize = 28;
// AyahMarker/preview.html: the markers shown, in order.
const List<({int number, bool playing, double size})> _ayahMarkers = [
  (number: 5, playing: false, size: AppSizes.ayahMarker),
  (number: 42, playing: false, size: AppSizes.ayahMarker),
  (number: 255, playing: false, size: AppSizes.ayahMarker),
  (number: 1, playing: true, size: AppSizes.ayahMarker),
  (number: 286, playing: false, size: 36),
];

// The section files' galleries (D-086), drawn in this order in each theme
// after that theme's M0.2 block.
const List<Widget> _galleries = [
  MushafGallery(),
  ControlsGallery(),
  AudioGallery(),
  StudySearchGallery(),
  HomeShareGallery(),
  ResourcesGallery(),
];

/// Debug-only review page: every design-system widget, once in each reading
/// theme, laid out as the identity's previews show them.
class GalleryScreen extends StatelessWidget {
  const GalleryScreen({super.key});

  @override
  Widget build(BuildContext context) => QuranFontScope(
    font: QuranFont.app,
    child: Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.all(AppSpacing.space5),
                child: Semantics(
                  header: true,
                  child: Text(
                    AppLocalizations.of(context).galleryTitle,
                    style: AppTextStyles.screenTitle.copyWith(
                      color: context.colors.ink,
                    ),
                  ),
                ),
              ),
              for (final theme in ReadingTheme.values) ...[
                GalleryThemeBlock(theme: theme),
                for (final gallery in _galleries)
                  GalleryThemed(theme: theme, child: gallery),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

/// [child] as the gallery draws it in [theme]: under that theme, on its
/// ground, in its body text style, with a space-5 margin.
class GalleryThemed extends StatelessWidget {
  const GalleryThemed({required this.theme, required this.child, super.key});

  final ReadingTheme theme;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final data = buildAppTheme(theme);
    return Theme(
      data: data,
      child: Builder(
        builder: (context) => ColoredBox(
          color: context.colors.ground,
          child: DefaultTextStyle(
            style: data.textTheme.bodyMedium!,
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.space5),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// The gallery's M0.2 widgets in one [theme], on that theme's ground.
class GalleryThemeBlock extends StatelessWidget {
  const GalleryThemeBlock({required this.theme, super.key});

  final ReadingTheme theme;

  @override
  Widget build(BuildContext context) => GalleryThemed(
    theme: theme,
    child: _Sections(theme: theme),
  );
}

class _Sections extends StatefulWidget {
  const _Sections({required this.theme});

  final ReadingTheme theme;

  @override
  State<_Sections> createState() => _SectionsState();
}

class _SectionsState extends State<_Sections> {
  bool _tajweed = true;
  bool _keepAwake = false;
  int _level = 0;
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = context.colors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.space6,
      children: [
        Semantics(
          header: true,
          child: Text(
            _themeName(l10n, widget.theme),
            style: AppTextStyles.sectionTitle.copyWith(color: colors.ink),
          ),
        ),
        GallerySection(
          title: l10n.gallerySectionMark,
          child: galleryRow([
            for (final size in _markSizes) Mark(size: size),
            const GalleryBackdrop(
              color: Ramps.emerald700,
              child: Mark(
                size: _markOnEmeraldSize,
                variant: MarkVariant.emerald,
              ),
            ),
            const GalleryBackdrop(
              color: Ramps.emerald950,
              child: Mark(size: _markOnEmeraldSize, variant: MarkVariant.dark),
            ),
            IconTheme.merge(
              data: IconThemeData(color: colors.brandInk),
              child: const Mark(size: _markMonoSize, variant: MarkVariant.mono),
            ),
          ]),
        ),
        GallerySection(
          title: l10n.gallerySectionLockup,
          child: galleryRow([
            const Lockup(size: _lockupSize),
            const GalleryBackdrop(
              color: Ramps.emerald700,
              padding: AppSpacing.space4,
              child: Lockup(size: _lockupSize, onEmerald: true),
            ),
            const Lockup(stacked: true),
          ]),
        ),
        GallerySection(
          title: l10n.gallerySectionIcons,
          child: IconTheme.merge(
            data: IconThemeData(color: colors.primary),
            child: Wrap(
              spacing: AppSpacing.space4,
              runSpacing: AppSpacing.space4,
              children: [
                for (final name in IconName.values)
                  Icon(name, size: _iconSampleSize),
              ],
            ),
          ),
        ),
        GallerySection(
          title: l10n.gallerySectionButtons,
          child: galleryRow([
            Button(label: l10n.galleryButtonPrimary, onPressed: _none),
            Button(
              label: l10n.galleryButtonOutline,
              variant: ButtonVariant.outline,
              onPressed: _none,
            ),
            Button(
              label: l10n.galleryButtonTonal,
              variant: ButtonVariant.tonal,
              onPressed: _none,
            ),
            Button(
              label: l10n.galleryButtonText,
              variant: ButtonVariant.text,
              onPressed: _none,
            ),
            Button(label: l10n.galleryButtonDisabled, onPressed: null),
          ]),
        ),
        GallerySection(
          title: l10n.gallerySectionIconButtons,
          child: galleryRow([
            IconButton(
              icon: IconName.play,
              label: l10n.galleryIconButtonPlayFromHere,
              onPressed: _none,
            ),
            IconButton(
              icon: IconName.bookmark,
              label: l10n.galleryIconButtonBookmark,
              onPressed: _none,
            ),
            IconButton(
              icon: IconName.study,
              label: l10n.galleryIconButtonStudy,
              onPressed: _none,
            ),
            IconButton(
              icon: IconName.search,
              label: l10n.galleryIconButtonSearch,
              tone: IconButtonTone.tint,
              onPressed: _none,
            ),
            IconButton(
              icon: IconName.play,
              label: l10n.galleryIconButtonPlay,
              tone: IconButtonTone.solid,
              size: AppSizes.buttonHeight,
              onPressed: _none,
            ),
          ]),
        ),
        GallerySection(
          title: l10n.gallerySectionSwitches,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Switch(
                label: l10n.gallerySwitchTajweed,
                value: _tajweed,
                onChanged: (value) => setState(() => _tajweed = value),
              ),
              Switch(
                label: l10n.gallerySwitchKeepAwake,
                value: _keepAwake,
                onChanged: (value) => setState(() => _keepAwake = value),
              ),
            ],
          ),
        ),
        GallerySection(
          title: l10n.gallerySectionLevelSwitch,
          child: LevelSwitch(
            options: [l10n.levelSimple, l10n.levelMedium, l10n.levelStudy],
            selectedIndex: _level,
            onChanged: (index) => setState(() => _level = index),
            semanticLabel: l10n.levelLabel,
          ),
        ),
        GallerySection(
          title: l10n.gallerySectionTabBar,
          child: TabBar(
            items: [
              TabBarItem(IconName.home, l10n.tabHome),
              TabBarItem(IconName.mushaf, l10n.tabMushaf),
              TabBarItem(IconName.listen, l10n.tabListen),
              TabBarItem(IconName.study, l10n.tabStudy),
              TabBarItem(IconName.more, l10n.tabMore),
            ],
            currentIndex: _tab,
            onSelected: (index) => setState(() => _tab = index),
            semanticLabel: l10n.mainNavigationLabel,
          ),
        ),
        GallerySection(
          title: l10n.gallerySectionQuranText,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpacing.space3,
            children: [
              for (final size in QuranTextSize.values)
                QuranText(GallerySamples.text(l10n), size: size),
            ],
          ),
        ),
        GallerySection(
          title: l10n.gallerySectionAyahMarker,
          child: galleryRow([
            for (final (:number, :playing, :size) in _ayahMarkers)
              AyahMarker(number: number, playing: playing, size: size),
          ]),
        ),
        GallerySection(
          title: l10n.gallerySectionSurahHeader,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpacing.space4,
            children: [
              SurahHeader(
                name: GallerySamples.surahName(l10n),
                size: SurahHeaderSize.lg,
                info: l10n.sampleInfo,
              ),
              SurahHeader(name: GallerySamples.surahName(l10n)),
            ],
          ),
        ),
      ],
    );
  }
}

void _none() {}

String _themeName(AppLocalizations l10n, ReadingTheme theme) => switch (theme) {
  ReadingTheme.paper => l10n.themePaper,
  ReadingTheme.night => l10n.themeNight,
  ReadingTheme.sepia => l10n.themeSepia,
  ReadingTheme.contrast => l10n.themeContrast,
};
