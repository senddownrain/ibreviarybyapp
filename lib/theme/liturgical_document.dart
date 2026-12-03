import 'package:flutter/material.dart';
import 'package:flutter_html/flutter_html.dart';
import 'package:mybrev_flutter/theme/reader.dart';

/// The same unspoken direction in HTML documents of different domains.
Style readerRubricHtmlStyle({
  required ReaderTheme reader,
  required TextStyle body,
  Margins? margin,
  TextAlign? textAlign,
}) {
  final rubric = reader.rubricBlock(body.fontSize ?? 16);
  return Style(
    color: rubric.color,
    fontFamily: body.fontFamily,
    fontSize: FontSize(rubric.fontSize!),
    lineHeight: LineHeight(rubric.height!),
    fontStyle: rubric.fontStyle,
    fontWeight: rubric.fontWeight,
    margin: margin,
    textAlign: textAlign,
  );
}

/// Shared HTML role styling for document surfaces. Screen renderers may add
/// structure-specific rules (choirs, intercessions), but roles live here.
Map<String, Style> liturgicalDocumentStyles({
  required ReaderTheme reader,
  required TextStyle body,
  double paragraphAfter = LiturgicalSpacing.paragraphAfter,
}) {
  final size = body.fontSize ?? 16;
  final heading = reader.hourSectionHeading(size);
  final reference = reader.referenceStyle(size);
  final metadataSize = reader.metadata(size).fontSize!;
  final psalmSubtitleSize = reader.psalmSubtitle(size).fontSize!;
  return {
    'body': Style(
      fontSize: FontSize(size),
      fontFamily: body.fontFamily,
      fontWeight: body.fontWeight,
      color: body.color ?? reader.ink,
      lineHeight: LineHeight(body.height ?? ReaderTheme.bodyHeight),
      margin: Margins.zero,
      padding: HtmlPaddings.zero,
      textAlign: TextAlign.left,
    ),
    'p': Style(margin: Margins.only(bottom: paragraphAfter)),
    '.semantic-last': Style(margin: Margins.zero),
    '.liturgical-heading': Style(
      fontFamily: heading.fontFamily,
      fontSize: FontSize(heading.fontSize!),
      lineHeight: LineHeight(heading.height!),
      color: reader.rubric,
      fontWeight: heading.fontWeight,
      fontStyle: FontStyle.normal,
      margin: Margins.only(bottom: LiturgicalSpacing.sectionTitleToBody),
    ),
    '.liturgical-service-heading': Style(
      fontSize: FontSize(metadataSize),
      lineHeight: LineHeight(ReaderTheme.metadataHeight),
      color: reader.rubric,
      fontWeight: FontWeight.normal,
      fontStyle: FontStyle.normal,
      margin: Margins.only(bottom: LiturgicalSpacing.metadataToBody),
    ),
    '.liturgical-reference': Style(
      textAlign: TextAlign.right,
      fontSize: FontSize(metadataSize),
      lineHeight: LineHeight(ReaderTheme.referenceHeight),
      color: reader.rubric,
      fontWeight: FontWeight.normal,
      fontStyle: FontStyle.normal,
      margin: Margins.only(bottom: LiturgicalSpacing.metadataToBody),
    ),
    '.liturgical-subheading': Style(
      fontSize: FontSize(metadataSize),
      lineHeight: LineHeight(ReaderTheme.metadataHeight),
      color: reader.muted,
      margin: Margins.only(bottom: LiturgicalSpacing.metadataToBody),
    ),
    '.psalm-metadata': Style(textAlign: TextAlign.center),
    '.psalm-subtitle': Style(
      fontSize: FontSize(psalmSubtitleSize),
      lineHeight: LineHeight(ReaderTheme.metadataHeight),
      color: reader.muted,
      fontStyle: FontStyle.italic,
      textAlign: TextAlign.center,
    ),
    '.office-reading-pericope-title': Style(
      fontSize: FontSize(metadataSize),
      lineHeight: LineHeight(ReaderTheme.metadataHeight),
      color: reader.rubric,
      fontStyle: FontStyle.italic,
      margin: Margins.only(top: 8, bottom: 14),
      textAlign: TextAlign.left,
    ),
    '.office-reading-source': Style(
      fontSize: FontSize(size),
      fontWeight: FontWeight.w700,
      color: reader.ink,
      margin: Margins.only(bottom: 5),
      textAlign: TextAlign.left,
    ),
    '.office-reading-bibliography': Style(
      fontSize: FontSize(size * .84),
      lineHeight: LineHeight(ReaderTheme.metadataHeight),
      color: reader.muted,
      margin: Margins.zero,
      textAlign: TextAlign.left,
    ),
    '.liturgical-rubric': readerRubricHtmlStyle(reader: reader, body: body),
    '.office-speaker': Style(color: reader.rubric, fontWeight: FontWeight.w700),
    '.liturgical-rubric-inline': Style(color: reader.rubric),
    '.liturgical-reading-reference': Style(
      textAlign: TextAlign.right,
      color: reader.rubric,
      fontFamily: body.fontFamily,
      fontSize: FontSize(reference.fontSize!),
      lineHeight: LineHeight(reference.height!),
      fontWeight: reference.fontWeight,
    ),
    '.psalm-marker': Style(color: reader.rubric, fontWeight: FontWeight.w600),
    '.ora-sub': Style(
      fontSize: FontSize(psalmSubtitleSize),
      lineHeight: LineHeight(ReaderTheme.metadataHeight),
      color: reader.muted,
      fontStyle: FontStyle.italic,
      textAlign: TextAlign.center,
    ),
    '.responsory-turn': Style(
      fontSize: FontSize(size),
      lineHeight: LineHeight(ReaderTheme.responsoryHeight),
      // Reset both edges: a bottom-only margin retains HTML paragraph spacing.
      margin: Margins.zero,
      padding: HtmlPaddings.zero,
    ),
    '.intercessions__intro': Style(
      margin: Margins.only(bottom: LiturgicalSpacing.intercessionIntroAfter),
    ),
    '.intercessions__refrain': Style(
      margin: Margins.only(
        top: 4,
        bottom: LiturgicalSpacing.intercessionRefrainAfter,
      ),
      color: reader.ink,
      fontWeight: FontWeight.w700,
    ),
    '.intercessions__petition': Style(
      margin: Margins.only(
        top: LiturgicalSpacing.intercessionPetitionBefore,
        bottom: LiturgicalSpacing.intercessionPetitionAfter,
      ),
    ),
    '.intercessions__response': Style(
      margin: Margins.only(
        left: LiturgicalSpacing.intercessionResponseInset,
        bottom: LiturgicalSpacing.intercessionResponseAfter,
      ),
      color: reader.ink,
    ),
    '.intercessions__marker': Style(color: reader.rubric),
    '.intercessions__conclusion': Style(
      margin: Margins.only(top: LiturgicalSpacing.intercessionConclusionBefore),
      color: reader.muted,
      fontStyle: FontStyle.italic,
    ),
    '.intercessions__response.semantic-last': Style(
      margin: Margins.only(left: LiturgicalSpacing.intercessionResponseInset),
    ),
    '.intercessions__conclusion.semantic-last': Style(
      margin: Margins.only(top: LiturgicalSpacing.intercessionConclusionBefore),
    ),
  };
}

class LiturgicalSectionDivider extends StatelessWidget {
  const LiturgicalSectionDivider({super.key, required this.bodySize});

  final double bodySize;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.symmetric(
      vertical: LiturgicalSpacing.forBody(
        LiturgicalSpacing.dividerInset,
        MediaQuery.textScalerOf(context).scale(bodySize),
      ),
    ),
    child: Divider(
      height: 1,
      thickness: 0.5,
      color: ReaderTheme.of(context).border,
    ),
  );
}

/// A responsory turn group has one renderer in short, full and daytime readings.
/// The normalized DOM keeps its inline emphasis and rubric markers intact.
class LiturgicalResponsoryBlock extends StatelessWidget {
  const LiturgicalResponsoryBlock({
    super.key,
    required this.html,
    required this.style,
  });

  final String html;
  final Map<String, Style> style;

  @override
  Widget build(BuildContext context) => Html(data: html, style: style);
}

/// A content heading owns the section gap only when no divider owns that
/// transition. The same title-to-body rhythm applies to both cases.
class LiturgicalSectionHeading extends StatelessWidget {
  const LiturgicalSectionHeading({
    super.key,
    required this.title,
    required this.bodySize,
    this.startsSection = false,
    this.spaceBefore = 0,
    this.spaceAfter = LiturgicalSpacing.sectionTitleToBody,
  });

  final String title;
  final double bodySize;
  final bool startsSection;
  final double spaceBefore;
  final double spaceAfter;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(
      top: startsSection ? LiturgicalSpacing.sectionBefore : spaceBefore,
      bottom: spaceAfter,
    ),
    child: Text(
      title.toUpperCase(),
      style: ReaderTheme.of(context).hourSectionHeading(bodySize),
    ),
  );
}

/// One header contract for short readings, including a narrow-width fallback.
class LiturgicalHeadingReferenceRow extends StatelessWidget {
  const LiturgicalHeadingReferenceRow({
    super.key,
    required this.title,
    required this.reference,
    required this.bodySize,
    this.spaceBefore = 0,
    this.spaceAfter = LiturgicalSpacing.sectionTitleToBody,
  });

  final String title;
  final String? reference;
  final double bodySize;
  final double spaceBefore;
  final double spaceAfter;

  @override
  Widget build(BuildContext context) {
    final reader = ReaderTheme.of(context);
    final titleStyle = reader.hourSectionHeading(bodySize);
    final displayTitle = title.toUpperCase();
    final referenceStyle = reader.rubricReference(bodySize);
    final ref = reference;
    if (ref == null || ref.isEmpty) {
      return LiturgicalSectionHeading(
        title: title,
        bodySize: bodySize,
        spaceBefore: spaceBefore,
        spaceAfter: spaceAfter,
      );
    }
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    double widthOf(String value, TextStyle style) {
      final painter = TextPainter(
        text: TextSpan(text: value, style: style),
        textDirection: direction,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final width = painter.width;
      painter.dispose();
      return width;
    }

    return Padding(
      padding: EdgeInsets.only(top: spaceBefore, bottom: spaceAfter),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final fits =
              widthOf(displayTitle, titleStyle) +
                  widthOf(ref, referenceStyle) +
                  12 <=
              constraints.maxWidth;
          final titleWidget = Text(displayTitle, style: titleStyle);
          final referenceWidget = Text(
            ref,
            style: referenceStyle,
            textAlign: TextAlign.right,
          );
          return fits
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Expanded(child: titleWidget),
                    const SizedBox(width: 12),
                    referenceWidget,
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    titleWidget,
                    const SizedBox(height: 4),
                    Text(
                      ref,
                      style: referenceStyle,
                      textAlign: TextAlign.start,
                    ),
                  ],
                );
        },
      ),
    );
  }
}
