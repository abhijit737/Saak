/// Spacing, sizes and breakpoints used by the Flutter shell.
///
/// Widgets read from here rather than inventing a new number each time. A layout
/// that is slightly inconsistent is harder to notice in review than a string
/// typo, which is why the numbers are named.
library;

/// Widths of the persistent chrome around the conversation.
abstract final class WorkspaceLayout {
  /// Organization switcher rail. Shown only when the person belongs to more than
  /// one organization, because a rail of one icon is wasted space.
  static const double organizationRailWidth = 64;

  /// Channel list beside the rail.
  static const double channelSidebarWidth = 260;

  /// Maximum width of a centred form (sign-in, empty states).
  static const double formMaxWidth = 400;

  /// Slightly wider empty-state column, so invitation copy does not wrap early.
  static const double emptyStateMaxWidth = 420;
}

/// Recurring paddings and radii.
abstract final class AppSpacing {
  static const double xxs = 2;
  static const double xs = 4;
  static const double sm = 6;
  static const double md = 8;
  static const double lg = 12;
  static const double xl = 16;
  static const double xxl = 20;
  static const double xxxl = 24;
  static const double huge = 32;

  /// Default corner radius for tiles and banners.
  static const double radius = 8;

  /// Slightly tighter radius for compact list rows.
  static const double radiusTight = 6;

  /// Organization-rail tile radius.
  static const double radiusRail = 10;
}

/// Icon and avatar sizes.
abstract final class AppIconSizes {
  static const double tiny = 13;
  static const double small = 15;
  static const double medium = 16;
  static const double regular = 18;
  static const double large = 20;
  static const double extraLarge = 28;
  static const double emptyState = 48;
  static const double hero = 56;

  /// Avatar radius next to a message.
  static const double avatarRadius = 18;

  /// Reserved column so grouped messages stay aligned under the avatar.
  static const double avatarColumnWidth = 40;

  /// Organization-rail tile height.
  static const double railTileHeight = 40;

  /// Stroke width of inline progress indicators.
  static const double progressStroke = 2;
}

/// Opacity values used when tinting a selected row.
abstract final class AppOpacities {
  /// Selected-channel highlight over the primary colour.
  static const double selectedRow = 0.12;

  /// Hairline dividers that must not compete with content.
  static const double divider = 0.5;
}

/// How often the Slack import dialog asks the server for progress.
abstract final class ImportUiTimings {
  /// Pause between a finished pass and the next status read.
  static const Duration pollInterval = Duration(seconds: 2);
}

/// Slack-style huddle window sizes and colours.
abstract final class HuddleLayout {
  static const double windowMaxWidth = 920;
  static const double windowMaxHeight = 640;
  static const double radius = 20;
  static const double tileWidth = 220;
  static const double tileHeight = 180;
  static const double shareWidth = 220;
  static const double shareHeight = 120;
  static const double controlSize = 48;
  static const double chatWidth = 260;
  static const double settingsWidth = 220;

  /// Soft pink / blue / white, matching the Slack huddle chrome.
  static const int gradientStart = 0xFFF6D6E0;
  static const int gradientMid = 0xFFE8EEF8;
  static const int gradientEnd = 0xFFFDFCFB;
}

/// LiveKit data-channel topics used inside a huddle.
abstract final class HuddleDataTopics {
  static const String chat = 'huddle-chat';
  static const String reaction = 'huddle-reaction';
}

abstract final class HuddleReactions {
  static const String defaultEmoji = '👍';
}

abstract final class HuddleUiTimings {
  static const Duration reactionVisible = Duration(seconds: 2);
}
