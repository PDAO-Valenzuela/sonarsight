import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../theme/app_theme.dart';
import '../utils/app_strings.dart';
import '../utils/app_ui_prefs.dart';
import '../services/accessible_announce.dart';
import '../services/tts_message_helper.dart';
import 'fit_or_scroll.dart';
import 'hold_to_speak_button.dart';
import 'overlay_bottom_chrome.dart';

/// Gradient page header used on Savings and now every other screen.
class AppScreenHeader extends StatelessWidget {
  final String title;
  final VoidCallback? onBack;
  final String? backSemanticLabel;
  final List<Widget> actions;
  final Widget? titleWidget;
  final bool excludeTitleSemantics;

  const AppScreenHeader({
    super.key,
    required this.title,
    this.onBack,
    this.backSemanticLabel,
    this.actions = const [],
    this.titleWidget,
    this.excludeTitleSemantics = false,
  });

  @override
  Widget build(BuildContext context) {
    final backLabel = backSemanticLabel ?? AppStrings.get('back_button');
    const titleStyle = TextStyle(
      color: AppColors.onBrandFill,
      fontSize: 24,
      fontWeight: FontWeight.w900,
      height: 1.1,
    );
    final titleChild =
        titleWidget ??
        Text(
          title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: titleStyle,
        );

    // One TalkBack node for back + title so Ipon, History, and other
    // screens announce the same way. Period (not comma) so Filipino
    // TalkBack does not say "kuwit".
    final Widget leading;
    if (onBack != null) {
      leading = Semantics(
        button: true,
        header: true,
        excludeSemantics: true,
        label: a11yText('$title. $backLabel'),
        onTap: onBack,
        child: Row(
          children: [
            IconButton(
              key: const Key('app_header_back'),
              onPressed: onBack,
              tooltip: backLabel,
              icon: const Icon(
                Icons.chevron_left_rounded,
                size: 34,
                color: AppColors.onBrandFill,
              ),
            ),
            const SizedBox(width: 4),
            Expanded(child: titleChild),
          ],
        ),
      );
    } else {
      // Match the inset of screens that show a back chevron so the title
      // is not flush against the left edge of the navy header.
      leading = Semantics(
        header: true,
        excludeSemantics: excludeTitleSemantics,
        label: excludeTitleSemantics ? a11yText(title) : null,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
          child: titleChild,
        ),
      );
    }

    return AnnotatedRegion(
      value: AppColors.statusBarLightIcons,
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.fromLTRB(
          4,
          // viewPadding keeps the navy fill under the status bar in immersive mode
          // (padding.top becomes 0 when system bars are hidden).
          8 + MediaQuery.viewPaddingOf(context).top,
          actions.isEmpty ? 16 : 8,
          14,
        ),
        decoration: AppColors.headerDecoration,
        child: actions.isEmpty
            ? leading
            : Semantics(
                explicitChildNodes: true,
                child: Row(
                  children: [
                    Expanded(child: leading),
                    ...actions,
                  ],
                ),
              ),
      ),
    );
  }
}

/// Text-only section title. WCAG 1.3.1 / 2.4.6: headings for structure,
/// not for hints, body copy, or buttons.
class AppHeading extends StatelessWidget {
  const AppHeading(
    this.text, {
    super.key,
    this.color,
    this.fontSize = 20,
    this.fontWeight = FontWeight.w800,
  });

  final String text;
  final Color? color;
  final double fontSize;
  final FontWeight fontWeight;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      excludeSemantics: true,
      label: talkBackText(text),
      child: Text(
        text,
        style: TextStyle(
          color: color ?? AppColors.textPrimary,
          fontSize: fontSize,
          fontWeight: fontWeight,
          height: 1.25,
        ),
      ),
    );
  }
}

class AppPrimaryButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final double height;
  final Color? backgroundColor;
  final Color? foregroundColor;

  const AppPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.height = 64,
    this.backgroundColor,
    this.foregroundColor,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: onPressed != null,
      excludeSemantics: true,
      label: talkBackText(label),
      onTap: onPressed,
      child: SizedBox(
      width: double.infinity,
      height: height,
      child: ElevatedButton(
        onPressed: onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: backgroundColor ?? AppColors.navy,
          foregroundColor: foregroundColor ?? AppColors.onBrandFill,
          disabledBackgroundColor: AppColors.disabled,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        child: ExcludeSemantics(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 24),
                const SizedBox(width: 10),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    height: 1.15,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }
}

class AppOutlinedButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final double height;

  const AppOutlinedButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.height = 56,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: onPressed != null,
      excludeSemantics: true,
      label: talkBackText(label),
      onTap: onPressed,
      child: SizedBox(
      width: double.infinity,
      height: height,
      child: OutlinedButton(
        onPressed: onPressed,
        child: ExcludeSemantics(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 24),
                const SizedBox(width: 10),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }
}

class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final VoidCallback? onTap;
  final Color? color;

  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(16, 16, 16, 16),
    this.radius = 20,
    this.onTap,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final decoration = BoxDecoration(
      color: color ?? AppColors.surface,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: AppColors.cardBorder, width: 2),
      boxShadow: AppColors.cardShadow,
    );

    if (onTap == null) {
      return Container(
        width: double.infinity,
        padding: padding,
        decoration: decoration,
        child: child,
      );
    }

    return Material(
      color: color ?? AppColors.surface,
      borderRadius: BorderRadius.circular(radius),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(radius),
        child: Container(
          width: double.infinity,
          padding: padding,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: AppColors.cardBorder, width: 2),
          ),
          child: child,
        ),
      ),
    );
  }
}

class AppActionRow extends StatelessWidget {
  final String title;
  final String? subtitle;
  final IconData icon;
  final VoidCallback onTap;

  const AppActionRow({
    super.key,
    required this.title,
    required this.icon,
    required this.onTap,
    this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      excludeSemantics: true,
      label: talkBackText(
        title,
        hint: subtitle,
      ),
      onTap: onTap,
      child: Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          constraints: const BoxConstraints(minHeight: 72),
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.cardBorder, width: 2),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppColors.iconTile,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: AppColors.onSurfaceBrand, size: 24),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: AppColors.onSurfaceBrand,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        height: 1.2,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        style: TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: AppColors.onSurfaceBrand,
                size: 28,
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }
}

/// In-flow status message. Use this instead of a floating SnackBar so the
/// text stays in the page reading order and does not cover other controls.
class AppStatusBanner extends StatelessWidget {
  final String message;
  final IconData icon;

  const AppStatusBanner({
    super.key,
    required this.message,
    this.icon = Icons.info_outline_rounded,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      readOnly: true,
      label: talkBackText(message),
      child: AppCard(
        color: AppColors.iconTile,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(
              child: Icon(icon, color: AppColors.onSurfaceBrand, size: 26),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: ExcludeSemantics(
                child: Text(
                  message,
                  style: TextStyle(
                    color: AppColors.onSurfaceBrand,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    height: 1.35,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Title first, close second. TalkBack otherwise lands on the X because it is
/// the first button, and the heading sits to the left (swipe back).
class AppSheetTitleBar extends StatelessWidget {
  final String title;
  final VoidCallback onClose;
  final String closeLabel;

  const AppSheetTitleBar({
    super.key,
    required this.title,
    required this.onClose,
    required this.closeLabel,
  });

  @override
  Widget build(BuildContext context) {
    return Focus(
      autofocus: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                sortKey: const OrdinalSortKey(0),
                label: a11yText(title),
                child: ExcludeSemantics(
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      color: AppColors.textPrimary,
                      height: 1.2,
                    ),
                  ),
                ),
              ),
            ),
            Semantics(
              sortKey: const OrdinalSortKey(1),
              child: AppSheetCloseButton(
                onPressed: onClose,
                semanticsLabel: closeLabel,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// High-contrast close control for surface bottom sheets (money, barangay,
/// history filters). Global IconButton used to be white for navy headers,
/// which made the X invisible on these sheets.
class AppSheetCloseButton extends StatelessWidget {
  final VoidCallback onPressed;
  final String semanticsLabel;

  const AppSheetCloseButton({
    super.key,
    required this.onPressed,
    required this.semanticsLabel,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      excludeSemantics: true,
      label: a11yText(semanticsLabel),
      onTap: onPressed,
      child: IconButton(
        onPressed: onPressed,
        tooltip: null,
        style: IconButton.styleFrom(
          foregroundColor: AppColors.onSurfaceBrand,
          backgroundColor: AppColors.iconTile,
          minimumSize: const Size(48, 48),
          side: BorderSide(color: AppColors.onSurfaceBrand, width: 2),
        ),
        icon: Icon(
          Icons.close_rounded,
          size: 28,
          color: AppColors.onSurfaceBrand,
        ),
      ),
    );
  }
}

/// White circular header action used on Camera (flash, report).
class AppHeaderIconButton extends StatelessWidget {
  final IconData icon;
  final String semanticsLabel;
  final VoidCallback onTap;
  final OrdinalSortKey? sortKey;

  const AppHeaderIconButton({
    super.key,
    required this.icon,
    required this.semanticsLabel,
    required this.onTap,
    this.sortKey,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      sortKey: sortKey,
      button: true,
      label: a11yText(semanticsLabel),
      excludeSemantics: true,
      onTap: onTap,
      child: IconButton(
        onPressed: onTap,
        tooltip: a11yText(semanticsLabel),
        icon: Icon(icon, color: AppColors.onBrandFill, size: 26),
      ),
    );
  }
}

enum AppConfirmTone { primary, danger }

/// Full-width confirmation card used by [showAppConfirmDialog] and overlays.
class AppConfirmDialog extends StatelessWidget {
  final String title;
  final String message;
  final String cancelLabel;
  final String confirmLabel;
  final VoidCallback onCancel;
  final VoidCallback onConfirm;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;
  final AppConfirmTone tone;
  final IconData icon;
  final bool announceAsLiveRegion;

  const AppConfirmDialog({
    super.key,
    required this.title,
    required this.message,
    required this.cancelLabel,
    required this.confirmLabel,
    required this.onCancel,
    required this.onConfirm,
    this.secondaryLabel,
    this.onSecondary,
    this.tone = AppConfirmTone.primary,
    this.icon = Icons.help_outline_rounded,
    this.announceAsLiveRegion = false,
  });

  @override
  Widget build(BuildContext context) {
    final isDanger = tone == AppConfirmTone.danger;
    final accent = isDanger ? AppColors.danger : AppColors.navy;
    final soft = isDanger ? AppColors.dangerSoft : AppColors.iconTile;

    final titleColor = AppColors.onSurfaceBrand;

    return Semantics(
      explicitChildNodes: true,
      child: Material(
        color: AppColors.surface,
        elevation: 12,
        shadowColor: AppColors.shadowStrong,
        borderRadius: BorderRadius.circular(24),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: ExcludeSemantics(
                  child: Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      color: soft,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(icon, color: accent, size: 32),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              if (announceAsLiveRegion)
                Semantics(
                  liveRegion: true,
                  excludeSemantics: true,
                  label: talkBackText('$title. $message'),
                  child: Column(
                    children: [
                      Text(
                        title,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: titleColor,
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        message,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                )
              else ...[
                Semantics(
                  header: true,
                  sortKey: const OrdinalSortKey(0),
                  child: Text(
                    title,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: titleColor,
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      height: 1.2,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    height: 1.35,
                  ),
                ),
              ],
              const SizedBox(height: 22),
              Semantics(
                button: true,
                excludeSemantics: true,
                label: talkBackText(cancelLabel),
                onTap: onCancel,
                child: AppOutlinedButton(
                  label: cancelLabel,
                  onPressed: onCancel,
                ),
              ),
              if (secondaryLabel != null && onSecondary != null) ...[
                const SizedBox(height: 10),
                Semantics(
                  button: true,
                  excludeSemantics: true,
                  label: talkBackText(secondaryLabel!),
                  onTap: onSecondary,
                  child: AppOutlinedButton(
                    label: secondaryLabel!,
                    onPressed: onSecondary,
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Semantics(
                button: true,
                excludeSemantics: true,
                label: talkBackText(confirmLabel),
                onTap: onConfirm,
                child: AppPrimaryButton(
                  label: confirmLabel,
                  height: 56,
                  backgroundColor: accent,
                  onPressed: onConfirm,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<bool> showAppConfirmDialog({
  required BuildContext context,
  required String title,
  required String message,
  required String cancelLabel,
  required String confirmLabel,
  AppConfirmTone tone = AppConfirmTone.primary,
  IconData icon = Icons.help_outline_rounded,
  Future<void> Function(String speech)? speak,
}) async {
  // Speak the same wording shown on the dialog.
  if (speak != null) {
    unawaited(
      speak(
        confirmDialogSpeech(
          title: title,
          message: message,
          cancelLabel: cancelLabel,
          confirmLabel: confirmLabel,
        ),
      ),
    );
  }

  final result = await Navigator.of(context).push<bool>(
    _AppOverlayRoute<bool>(
      alignment: Alignment.center,
      builder: (dialogContext) {
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          child: AppConfirmDialog(
            title: title,
            message: message,
            cancelLabel: cancelLabel,
            confirmLabel: confirmLabel,
            tone: tone,
            icon: icon,
            onCancel: () => Navigator.of(dialogContext).pop(false),
            onConfirm: () => Navigator.of(dialogContext).pop(true),
          ),
        );
      },
    ),
  );
  return result ?? false;
}

/// Same overlay card as [showAppConfirmDialog], with an extra middle action.
Future<T?> showAppChoiceDialog<T>({
  required BuildContext context,
  required String title,
  required String message,
  required String cancelLabel,
  required String confirmLabel,
  required T confirmValue,
  String? secondaryLabel,
  T? secondaryValue,
  AppConfirmTone tone = AppConfirmTone.primary,
  IconData icon = Icons.help_outline_rounded,
  Future<void> Function(String speech)? speak,
}) async {
  if (speak != null) {
    final spoken = secondaryLabel == null
        ? confirmDialogSpeech(
            title: title,
            message: message,
            cancelLabel: cancelLabel,
            confirmLabel: confirmLabel,
          )
        : '$title. $message. $cancelLabel. $secondaryLabel. $confirmLabel.';
    unawaited(speak(spoken));
  }

  return Navigator.of(context).push<T>(
    _AppOverlayRoute<T>(
      alignment: Alignment.center,
      builder: (dialogContext) {
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          child: AppConfirmDialog(
            title: title,
            message: message,
            cancelLabel: cancelLabel,
            confirmLabel: confirmLabel,
            secondaryLabel: secondaryLabel,
            tone: tone,
            icon: icon,
            onCancel: () => Navigator.of(dialogContext).pop(),
            onSecondary: secondaryLabel == null
                ? null
                : () => Navigator.of(dialogContext).pop(secondaryValue),
            onConfirm: () => Navigator.of(dialogContext).pop(confirmValue),
          ),
        );
      },
    ),
  );
}

/// Bottom sheet that slides up over a grey scrim so sighted users still see
/// the form behind it. [BlockSemantics] hides that form from TalkBack so the
/// sheet is the only readable destination.
Future<T?> showAppPopupSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = true,
  String? semanticLabel,
  Widget? persistentFooter,
}) {
  return Navigator.of(context).push<T>(
    _AppOverlayRoute<T>(
      builder: builder,
      alignment: Alignment.bottomCenter,
      isScrollControlled: isScrollControlled,
      semanticLabel: semanticLabel,
      persistentFooter: persistentFooter,
    ),
  );
}

/// Full-screen picker. Custom transparent overlays stay in the same
/// TalkBack window as the form, so the reader keeps speaking the page behind
/// the sheet. A real [MaterialPageRoute] is a new screen.
Future<T?> showAppModalSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = false,
  String? semanticLabel,
}) {
  return Navigator.of(context).push<T>(
    MaterialPageRoute(
      fullscreenDialog: true,
      settings: RouteSettings(name: semanticLabel),
      builder: (pageContext) {
        return _AppModalSheetScaffold(child: builder(pageContext));
      },
    ),
  );
}

/// Keeps Back / Home / Back-to-top on picker screens (filters, date, category).
class _AppModalSheetScaffold extends StatefulWidget {
  final Widget child;

  const _AppModalSheetScaffold({required this.child});

  @override
  State<_AppModalSheetScaffold> createState() => _AppModalSheetScaffoldState();
}

class _AppModalSheetScaffoldState extends State<_AppModalSheetScaffold> {
  final _scroll = ScrollController();
  final FocusNode _topFocus = FocusNode(debugLabel: 'overlayModalTop');

  @override
  void dispose() {
    _topFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _scrollToTop() async {
    await scrollToTopThenFocus(
      controller: _scroll,
      headerFocus: _topFocus,
      context: context,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surface,
      body: PrimaryScrollController(
        controller: _scroll,
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              controller: _scroll,
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: Focus(
                  focusNode: _topFocus,
                  child: widget.child,
                ),
              ),
            );
          },
        ),
      ),
      bottomNavigationBar: OverlayBottomChrome(
        onBack: () => Navigator.of(context).maybePop(),
        onHome: () {
          Navigator.of(context).popUntil((route) => route.isFirst);
        },
        onBackToTop: () => unawaited(_scrollToTop()),
      ),
    );
  }
}

class _AppOverlayRoute<T> extends PageRoute<T> {
  _AppOverlayRoute({
    required this.builder,
    required this.alignment,
    this.isScrollControlled = false,
    this.semanticLabel,
    this.persistentFooter,
  });

  final WidgetBuilder builder;
  final Alignment alignment;
  final bool isScrollControlled;
  final String? semanticLabel;
  final Widget? persistentFooter;

  @override
  bool get opaque => false;

  @override
  bool get barrierDismissible => false;

  @override
  bool get semanticsDismissible => false;

  @override
  Color? get barrierColor => AppColors.barrier;

  @override
  String? get barrierLabel => null;

  @override
  bool get maintainState => true;

  @override
  bool get fullscreenDialog => true;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 220);

  @override
  Widget buildModalBarrier() {
    return ExcludeSemantics(child: super.buildModalBarrier());
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final media = MediaQuery.of(context);
    final content = builder(context);
    final sheet = alignment == Alignment.center
        ? content
        : Material(
            color: AppColors.surface,
            elevation: 8,
            shadowColor: AppColors.shadowStrong,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            clipBehavior: Clip.antiAlias,
            child: content,
          );

    final footer = persistentFooter;
    final footerReserve = (footer == null ? 0.0 : kHoldToSpeakHeight) +
        (AppUiPrefs.showQuickNavFor(context) ? AppQuickNavBar.height : 0.0);
    final maxHeight = (isScrollControlled
            ? media.size.height * 0.86
            : media.size.height) -
        footerReserve;
    final aligned = Align(
      alignment: alignment,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: maxHeight,
          maxWidth: media.size.width,
        ),
        child: alignment == Alignment.bottomCenter
            ? SizedBox(
                width: media.size.width,
                height: isScrollControlled ? maxHeight : null,
                child: sheet,
              )
            : sheet,
      ),
    );

    // Full-screen stack: hide the route behind this overlay, then keep the
    // sheet as the only TalkBack destination. A scopesRoute on the sheet
    // alone left the form behind reachable, so TalkBack ignored the dialog.
    // Hold-to-speak stays in this same route so it is not covered.
    return Stack(
      fit: StackFit.expand,
      children: [
        const BlockSemantics(blocking: true, child: SizedBox.expand()),
        Semantics(
          container: true,
          scopesRoute: true,
          namesRoute: true,
          explicitChildNodes: true,
          label: semanticLabel == null || semanticLabel!.isEmpty
              ? null
              : talkBackText(semanticLabel!),
          child: _OverlayNavChrome(
            footer: footer,
            // Always keep tap-to-speak / easy nav at the bottom of the screen.
            micOnTop: false,
            child: MediaQuery.removePadding(
              context: context,
              removeTop: alignment == Alignment.bottomCenter,
              child: aligned,
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    if (alignment == Alignment.bottomCenter) {
      return SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 1),
          end: Offset.zero,
        ).animate(curved),
        child: child,
      );
    }
    return FadeTransition(opacity: curved, child: child);
  }
}

/// Spoken text that mirrors the visible confirmation dialog.
String confirmDialogSpeech({
  required String title,
  required String message,
  required String cancelLabel,
  required String confirmLabel,
}) {
  return '$title. $message. $cancelLabel. $confirmLabel.';
}

class _OverlayNavChrome extends StatefulWidget {
  final Widget child;
  final Widget? footer;
  /// Confirm dialogs put the mic above the card so it stays reachable.
  final bool micOnTop;

  const _OverlayNavChrome({
    required this.child,
    this.footer,
    this.micOnTop = false,
  });

  @override
  State<_OverlayNavChrome> createState() => _OverlayNavChromeState();
}

class _OverlayNavChromeState extends State<_OverlayNavChrome> {
  final _scroll = ScrollController();
  final FocusNode _topFocus = FocusNode(debugLabel: 'overlayPopupTop');

  @override
  void dispose() {
    _topFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    void onBack() => Navigator.of(context).maybePop();
    void onHome() {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
    Future<void> onBackToTop() => scrollToTopThenFocus(
          controller: _scroll,
          headerFocus: _topFocus,
          context: context,
        );

    // Report (and similar) pass [persistentFooter] as the real mic so voice
    // stays in this route. OverlayBottomChrome already embeds its own mic —
    // stacking both produced two "Tap to speak" bars on money/barangay sheets.
    final footer = widget.footer;
    final chrome = footer != null
        ? AppBottomChrome(
            onBack: onBack,
            onHome: onHome,
            onBackToTop: () => unawaited(onBackToTop()),
            mic: footer,
          )
        : OverlayBottomChrome(
            onBack: onBack,
            onHome: onHome,
            onBackToTop: () => unawaited(onBackToTop()),
          );

    final body = Expanded(
      child: PrimaryScrollController(
        controller: _scroll,
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              controller: _scroll,
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: Focus(
                  focusNode: _topFocus,
                  child: widget.child,
                ),
              ),
            );
          },
        ),
      ),
    );

    // Material is required here: the sheet body already has its own Material,
    // but the mic/nav footer sits beside it. Without this ancestor, Flutter
    // paints the classic yellow double-underline under "Tap to speak".
    return Material(
      type: MaterialType.transparency,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: widget.micOnTop ? [chrome, body] : [body, chrome],
      ),
    );
  }
}

/// Slim Android-style nav strip (Back / Home / Back-to-top).
///
/// Kept short (~48px) so [HoldToSpeakButton] stays the primary bottom control
/// and the UI does not feel like two full toolbars stacked.
class AppQuickNavBar extends StatelessWidget {
  static const double height = 48;

  final VoidCallback onBack;
  final VoidCallback onHome;
  final VoidCallback onBackToTop;

  const AppQuickNavBar({
    super.key,
    required this.onBack,
    required this.onHome,
    required this.onBackToTop,
  });

  @override
  Widget build(BuildContext context) {
    final items = <Widget>[
      _QuickNavItem(
        icon: Icons.arrow_back_rounded,
        label: AppStrings.get('back_button'),
        onTap: onBack,
      ),
      _QuickNavItem(
        icon: Icons.home_rounded,
        label: AppStrings.get('nav_home'),
        onTap: onHome,
      ),
      _QuickNavItem(
        icon: Icons.vertical_align_top_rounded,
        label: AppStrings.get('nav_back_to_top'),
        onTap: onBackToTop,
      ),
    ];

    return Material(
      color: AppColors.surface,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(color: AppColors.cardBorder, width: 1),
          ),
        ),
        child: SizedBox(
          height: height,
          child: Semantics(
            container: true,
            explicitChildNodes: true,
            child: Row(children: [
              for (final item in items) Expanded(child: item),
            ]),
          ),
        ),
      ),
    );
  }
}

class _QuickNavItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _QuickNavItem({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      excludeSemantics: true,
      label: talkBackText(label),
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 24, color: AppColors.onSurfaceBrand),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppColors.onSurfaceBrand,
                fontSize: 14,
                fontWeight: FontWeight.w800,
                height: 1.1,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Stacks [AppQuickNavBar] above an optional mic bar without doubling chrome.
class AppBottomChrome extends StatelessWidget {
  final VoidCallback onBack;
  final VoidCallback onHome;
  final VoidCallback onBackToTop;
  final Widget? mic;

  const AppBottomChrome({
    super.key,
    required this.onBack,
    required this.onHome,
    required this.onBackToTop,
    this.mic,
  });

  /// Total height of Back/Home/Top plus optional Hold to Speak.
  static double reserved({
    required bool includeMic,
    double micHeight = kHoldToSpeakHeight,
    BuildContext? context,
  }) {
    final nav =
        AppUiPrefs.showQuickNavFor(context) ? AppQuickNavBar.height : 0.0;
    return nav + (includeMic ? micHeight : 0.0);
  }

  /// Total height when the shared mic bar is present (nav + mic).
  static double heightWithMic({double micHeight = kHoldToSpeakHeight}) =>
      reserved(includeMic: true, micHeight: micHeight);

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: AppUiPrefs.quickNavAlways,
      builder: (context, enabled, child) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (enabled)
              AppQuickNavBar(
                onBack: onBack,
                onHome: onHome,
                onBackToTop: onBackToTop,
              ),
            ?mic,
          ],
        );
      },
    );
  }
}

/// Compact FIL | EN switch on the Home menu (below the navy header).
///
/// One capsule, not two Settings-style radio cards — keeps language on Home
/// for TalkBack users without bloating the brand header.
class AppLanguageSegmentedToggle extends StatelessWidget {
  final String selectedCode;
  final ValueChanged<String> onChanged;

  const AppLanguageSegmentedToggle({
    super.key,
    required this.selectedCode,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final isEnglish = selectedCode == 'en';
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.cardBorder, width: 1.5),
        boxShadow: AppColors.cardShadow,
      ),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Row(
          children: [
            Expanded(
              child: _LanguageSegment(
                shortLabel: AppStrings.get('lang_fil_short'),
                fullLabel: AppStrings.get('lang_tagalog'),
                selected: !isEnglish,
                onTap: () => onChanged('tl'),
              ),
            ),
            Expanded(
              child: _LanguageSegment(
                shortLabel: AppStrings.get('lang_en_short'),
                fullLabel: AppStrings.get('lang_english'),
                selected: isEnglish,
                onTap: () => onChanged('en'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LanguageSegment extends StatelessWidget {
  final String shortLabel;
  final String fullLabel;
  final bool selected;
  final VoidCallback onTap;

  const _LanguageSegment({
    required this.shortLabel,
    required this.fullLabel,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      excludeSemantics: true,
      label: talkBackText(
        fullLabel,
        hint: selected
            ? AppStrings.get('state_selected')
            : AppStrings.get('state_not_selected'),
      ),
      onTap: onTap,
      child: Material(
        color: selected ? AppColors.navy : Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: SizedBox(
            height: 42,
            child: Center(
              child: Text(
                shortLabel,
                style: TextStyle(
                  color: selected ? Colors.white : AppColors.onSurfaceBrand,
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.4,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Compact language choice used on Home and Settings.
class AppLanguageChoiceTile extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool compact;

  const AppLanguageChoiceTile({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final minHeight = compact ? 44.0 : 56.0;
    final fontSize = compact ? 15.0 : 18.0;
    return Semantics(
      button: true,
      excludeSemantics: true,
      label: talkBackText(
        label,
        hint: selected
            ? AppStrings.get('state_selected')
            : AppStrings.get('state_not_selected'),
      ),
      onTap: onTap,
      child: Material(
        color: selected ? AppColors.iconTile : AppColors.surface,
        borderRadius: BorderRadius.circular(compact ? 12 : 16),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(compact ? 12 : 16),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: minHeight),
            child: Container(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 10 : 14,
                vertical: compact ? 8 : 12,
              ),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(compact ? 12 : 16),
                border: Border.all(
                  color: selected
                      ? AppColors.onSurfaceBrand
                      : AppColors.cardBorder,
                  width: selected ? 2 : 1.5,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    selected
                        ? Icons.radio_button_checked_rounded
                        : Icons.radio_button_off_rounded,
                    color: selected
                        ? AppColors.onSurfaceBrand
                        : AppColors.disabled,
                    size: compact ? 22 : 26,
                  ),
                  SizedBox(width: compact ? 8 : 12),
                  Expanded(
                    child: Text(
                      label,
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: fontSize,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Month / day / year / time steppers instead of the system calendar grid.
///
/// TalkBack can swipe the fields in order. Month names come from [AppStrings],
/// so English vs Taglish stays in sync with the rest of the app.
Future<DateTime?> showAccessibleDateTimePicker({
  required BuildContext context,
  required DateTime initialDateTime,
  required DateTime firstDate,
  required DateTime lastDate,
}) {
  return showAppModalSheet<DateTime>(
    context: context,
    semanticLabel: AppStrings.get('picker_when_title'),
    builder: (sheetContext) {
      return _AccessibleDateTimePickerPage(
        initialDateTime: initialDateTime,
        firstDate: firstDate,
        lastDate: lastDate,
      );
    },
  );
}

class _AccessibleDateTimePickerPage extends StatefulWidget {
  final DateTime initialDateTime;
  final DateTime firstDate;
  final DateTime lastDate;

  const _AccessibleDateTimePickerPage({
    required this.initialDateTime,
    required this.firstDate,
    required this.lastDate,
  });

  @override
  State<_AccessibleDateTimePickerPage> createState() =>
      _AccessibleDateTimePickerPageState();
}

class _AccessibleDateTimePickerPageState
    extends State<_AccessibleDateTimePickerPage> {
  late DateTime _when;
  bool _pickingMonth = false;

  @override
  void initState() {
    super.initState();
    _when = _clamp(widget.initialDateTime);
  }

  DateTime _clamp(DateTime value) {
    if (value.isBefore(widget.firstDate)) return widget.firstDate;
    if (value.isAfter(widget.lastDate)) return widget.lastDate;
    return value;
  }

  void _apply(DateTime next) {
    setState(() => _when = _clamp(next));
  }

  int get _hour12 {
    final hour = _when.hour % 12;
    return hour == 0 ? 12 : hour;
  }

  bool get _isPm => _when.hour >= 12;

  int _lastDayOfMonth(int year, int month) => DateTime(year, month + 1, 0).day;

  DateTime _withYmd(int year, int month, int day) {
    final last = _lastDayOfMonth(year, month);
    return DateTime(
      year,
      month,
      day.clamp(1, last),
      _when.hour,
      _when.minute,
    );
  }

  void _shiftMonth(int delta) {
    var year = _when.year;
    var month = _when.month + delta;
    if (month < 1) {
      year -= 1;
      month = 12;
    } else if (month > 12) {
      year += 1;
      month = 1;
    }
    _apply(_withYmd(year, month, _when.day));
  }

  void _shiftYear(int delta) {
    _apply(_withYmd(_when.year + delta, _when.month, _when.day));
  }

  void _shiftDay(int delta) {
    _apply(_when.add(Duration(days: delta)));
  }

  void _shiftHour(int delta) {
    _apply(_when.add(Duration(hours: delta)));
  }

  void _shiftMinute(int delta) {
    _apply(_when.add(Duration(minutes: delta)));
  }

  void _setMonth(int month) {
    _apply(_withYmd(_when.year, month, _when.day));
    setState(() => _pickingMonth = false);
  }

  void _setPm(bool pm) {
    if (pm == _isPm) return;
    _apply(_when.add(Duration(hours: pm ? 12 : -12)));
  }

  @override
  Widget build(BuildContext context) {
    final title = _pickingMonth
        ? AppStrings.get('picker_choose_month')
        : AppStrings.get('picker_when_title');
    return SafeArea(
      child: Column(
        children: [
          AppSheetTitleBar(
            title: title,
            onClose: () {
              if (_pickingMonth) {
                setState(() => _pickingMonth = false);
                return;
              }
              Navigator.of(context).pop();
            },
            closeLabel: AppStrings.get('back'),
          ),
          Expanded(
            child: FitOrScroll(
              controller: PrimaryScrollController.maybeOf(context),
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              child: _pickingMonth ? _monthList() : _steppers(),
            ),
          ),
          if (!_pickingMonth)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: AppPrimaryButton(
                label: AppStrings.get('picker_save'),
                onPressed: () => Navigator.of(context).pop(_when),
              ),
            ),
        ],
      ),
    );
  }

  Widget _monthList() {
    return Column(
      children: [
        for (var month = 1; month <= 12; month++) ...[
          if (month > 1) const SizedBox(height: 8),
          AppActionRow(
            title: localizedMonthName(month),
            icon: Icons.calendar_month_rounded,
            onTap: () => _setMonth(month),
            subtitle: month == _when.month
                ? AppStrings.get('state_selected')
                : AppStrings.get('state_not_selected'),
          ),
        ],
      ],
    );
  }

  Widget _steppers() {
    final monthName = localizedMonthName(_when.month);
    final minute = _when.minute.toString().padLeft(2, '0');
    return Column(
      children: [
        _stepperRow(
          field: AppStrings.get('picker_month'),
          value: monthName,
          onDecrease: () => _shiftMonth(-1),
          onIncrease: () => _shiftMonth(1),
          onValueTap: () => setState(() => _pickingMonth = true),
          valueHint: '$monthName. ${AppStrings.get('picker_choose_month')}',
        ),
        const SizedBox(height: 10),
        _stepperRow(
          field: AppStrings.get('picker_day'),
          value: '${_when.day}',
          onDecrease: () => _shiftDay(-1),
          onIncrease: () => _shiftDay(1),
        ),
        const SizedBox(height: 10),
        _stepperRow(
          field: AppStrings.get('picker_year'),
          value: '${_when.year}',
          onDecrease: () => _shiftYear(-1),
          onIncrease: () => _shiftYear(1),
        ),
        const SizedBox(height: 18),
        _stepperRow(
          field: AppStrings.get('picker_hour'),
          value: '$_hour12',
          onDecrease: () => _shiftHour(-1),
          onIncrease: () => _shiftHour(1),
        ),
        const SizedBox(height: 10),
        _stepperRow(
          field: AppStrings.get('picker_minute'),
          value: minute,
          onDecrease: () => _shiftMinute(-1),
          onIncrease: () => _shiftMinute(1),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _periodChip(
                label: AppStrings.get('picker_am'),
                selected: !_isPm,
                onTap: () => _setPm(false),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _periodChip(
                label: AppStrings.get('picker_pm'),
                selected: _isPm,
                onTap: () => _setPm(true),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _periodChip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final state = selected
        ? AppStrings.get('state_selected')
        : AppStrings.get('state_not_selected');
    return Semantics(
      button: true,
      excludeSemantics: true,
      label: talkBackText(label, hint: state),
      onTap: onTap,
      child: Material(
        color: selected ? AppColors.navy : AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            constraints: const BoxConstraints(minHeight: 56),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.cardBorder, width: 2),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: selected
                    ? AppColors.onBrandFill
                    : AppColors.textPrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _stepperRow({
    required String field,
    required String value,
    required VoidCallback onDecrease,
    required VoidCallback onIncrease,
    VoidCallback? onValueTap,
    String? valueHint,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.cardBorder, width: 2),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      child: Row(
        children: [
          _stepButton(
            icon: Icons.remove_rounded,
            label: talkBackText(
              AppStrings.get('picker_decrease'),
              hint: '$field. $value',
            ),
            onPressed: onDecrease,
          ),
          Expanded(
            child: onValueTap == null
                ? Semantics(
                    excludeSemantics: true,
                    label: talkBackText(field, hint: value),
                    child: _valueText(field, value),
                  )
                : Semantics(
                    button: true,
                    excludeSemantics: true,
                    label: talkBackText(field, hint: valueHint ?? value),
                    onTap: onValueTap,
                    child: InkWell(
                      onTap: onValueTap,
                      borderRadius: BorderRadius.circular(12),
                      child: _valueText(field, value),
                    ),
                  ),
          ),
          _stepButton(
            icon: Icons.add_rounded,
            label: talkBackText(
              AppStrings.get('picker_increase'),
              hint: '$field. $value',
            ),
            onPressed: onIncrease,
          ),
        ],
      ),
    );
  }

  Widget _valueText(String field, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        children: [
          Text(
            field,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: AppColors.textMuted,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w900,
              color: AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _stepButton({
    required IconData icon,
    required String label,
    required VoidCallback onPressed,
  }) {
    return Semantics(
      button: true,
      excludeSemantics: true,
      label: a11yText(label),
      onTap: onPressed,
      child: IconButton(
        onPressed: onPressed,
        icon: Icon(icon, color: AppColors.onSurfaceBrand, size: 28),
        tooltip: label,
        style: IconButton.styleFrom(
          minimumSize: const Size(48, 48),
          foregroundColor: AppColors.onSurfaceBrand,
        ),
      ),
    );
  }
}

