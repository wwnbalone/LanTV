import '../models/relay_config.dart';

/// Resolves M3U `catchup-source` templates and playseek parameters.
class CatchupTemplateResolver {
  const CatchupTemplateResolver._();

  static final RegExp _dollarExpr = RegExp(r'\$\{\((b|e)\)([^}]+)\}');
  static final RegExp _braceToken = RegExp(r'\{(utc|utcend|lutc|start|end)(?::([^}]+))?\}');

  /// Returns true when [template] contains any known catchup timestamp placeholder.
  static bool hasPlaceholders(String template) {
    return template.contains(r'${(') ||
        template.contains('{utc') ||
        template.contains('{lutc') ||
        template.contains('{start') ||
        template.contains('{end') ||
        template.contains('{duration}') ||
        template.contains('{Y}') ||
        template.contains('{m}') ||
        template.contains('{d}') ||
        template.contains('{H}') ||
        template.contains('{M}') ||
        template.contains('{S}');
  }

  /// Resolves a catchup playback URL for [startUtc]..[endUtc].
  static String resolve({
    required String liveUrl,
    required String catchupMode,
    required String catchupSource,
    required DateTime startUtc,
    required DateTime endUtc,
    CatchupTimezoneMode timezoneMode = CatchupTimezoneMode.utcPlus8,
    int seekOffsetSeconds = 0,
  }) {
    final sUtc = startUtc.toUtc().add(Duration(seconds: seekOffsetSeconds));
    final eUtc = endUtc.toUtc().add(Duration(seconds: seekOffsetSeconds));
    final durationSecs = eUtc.difference(sUtc).inSeconds.clamp(0, 86400 * 14);

    final mode = catchupMode.trim().toLowerCase();
    final template = catchupSource.trim();

    if (template.isEmpty) {
      return _appendPlayseek(
        liveUrl,
        sUtc,
        eUtc,
        timezoneMode: timezoneMode,
      );
    }

    String raw;
    if (mode == 'append' || template.startsWith('?') || template.startsWith('&')) {
      raw = _joinSuffix(liveUrl, template);
    } else {
      raw = template;
    }

    if (!hasPlaceholders(raw)) {
      return _appendPlayseek(raw, sUtc, eUtc, timezoneMode: timezoneMode);
    }

    // Resolve ${(b)...} and ${(e)...}
    var resolved = raw.replaceAllMapped(_dollarExpr, (match) {
      final kind = match.group(1); // 'b' or 'e'
      final spec = match.group(2)!;
      final base = kind == 'b' ? sUtc : eUtc;
      return _formatDollarSpec(base, spec, timezoneMode);
    });

    // Resolve {utc:YmdHMS}, {utcend:YmdHMS}, {lutc:YmdHMS}, {start:...}, {end:...}
    resolved = resolved.replaceAllMapped(_braceToken, (match) {
      final key = match.group(1)!;
      final fmt = match.group(2);
      final isEnd = key == 'utcend' || key == 'end';
      final isExplicitUtc = key == 'utc' || key == 'utcend';
      final target = isEnd ? eUtc : sUtc;
      final useUtc = isExplicitUtc
          ? (timezoneMode == CatchupTimezoneMode.utc)
          : (key == 'lutc' ? false : timezoneMode == CatchupTimezoneMode.utc);
      final dt = useUtc ? target : target.add(const Duration(hours: 8));
      if (fmt == null || fmt.isEmpty) {
        return (target.millisecondsSinceEpoch ~/ 1000).toString();
      }
      return _formatPhpStyle(dt, fmt);
    });

    // Single-component placeholders
    final bDt = timezoneMode == CatchupTimezoneMode.utc
        ? sUtc
        : sUtc.add(const Duration(hours: 8));
    resolved = resolved
        .replaceAll('{duration}', durationSecs.toString())
        .replaceAll('{Y}', _pad4(bDt.year))
        .replaceAll('{m}', _pad2(bDt.month))
        .replaceAll('{d}', _pad2(bDt.day))
        .replaceAll('{H}', _pad2(bDt.hour))
        .replaceAll('{M}', _pad2(bDt.minute))
        .replaceAll('{S}', _pad2(bDt.second));

    return resolved;
  }

  /// Appends `playseek=<start>-<end>` cleanly without duplicating query markers.
  static String appendPlayseekQuery(
    String url,
    DateTime startUtc,
    DateTime endUtc, {
    CatchupTimezoneMode timezoneMode = CatchupTimezoneMode.utcPlus8,
    int seekOffsetSeconds = 0,
  }) {
    final s = startUtc.toUtc().add(Duration(seconds: seekOffsetSeconds));
    final e = endUtc.toUtc().add(Duration(seconds: seekOffsetSeconds));
    return _appendPlayseek(url, s, e, timezoneMode: timezoneMode);
  }

  static String _appendPlayseek(
    String url,
    DateTime sUtc,
    DateTime eUtc, {
    required CatchupTimezoneMode timezoneMode,
  }) {
    final sDt = timezoneMode == CatchupTimezoneMode.utc
        ? sUtc
        : sUtc.add(const Duration(hours: 8));
    final eDt = timezoneMode == CatchupTimezoneMode.utc
        ? eUtc
        : eUtc.add(const Duration(hours: 8));
    final value = '${_formatCompact(sDt)}-${_formatCompact(eDt)}';
    final separator = url.contains('?') ? (url.endsWith('?') || url.endsWith('&') ? '' : '&') : '?';
    return '$url${separator}playseek=$value';
  }

  static String _joinSuffix(String base, String suffix) {
    final cleanSuffix = suffix.startsWith('?') || suffix.startsWith('&')
        ? suffix.substring(1)
        : suffix;
    if (cleanSuffix.isEmpty) return base;
    final separator = base.contains('?')
        ? (base.endsWith('?') || base.endsWith('&') ? '' : '&')
        : '?';
    return '$base$separator$cleanSuffix';
  }

  static String _formatDollarSpec(
    DateTime utcTime,
    String spec,
    CatchupTimezoneMode defaultTz,
  ) {
    var pattern = spec;
    var forceUtc = false;
    final pipeIdx = spec.indexOf('|');
    if (pipeIdx >= 0) {
      pattern = spec.substring(0, pipeIdx);
      final tzToken = spec.substring(pipeIdx + 1).trim().toUpperCase();
      if (tzToken == 'UTC' || tzToken == 'GMT' || tzToken == 'Z') {
        forceUtc = true;
      }
    }
    if (pattern == 'timestamp') {
      return (utcTime.millisecondsSinceEpoch ~/ 1000).toString();
    }
    final dt = (forceUtc || defaultTz == CatchupTimezoneMode.utc)
        ? utcTime
        : utcTime.add(const Duration(hours: 8));
    return _formatJavaStyle(dt, pattern);
  }

  static String _formatCompact(DateTime dt) =>
      '${_pad4(dt.year)}${_pad2(dt.month)}${_pad2(dt.day)}${_pad2(dt.hour)}${_pad2(dt.minute)}${_pad2(dt.second)}';

  static String _formatJavaStyle(DateTime dt, String pattern) {
    return pattern
        .replaceAll('yyyy', _pad4(dt.year))
        .replaceAll('MM', _pad2(dt.month))
        .replaceAll('dd', _pad2(dt.day))
        .replaceAll('HH', _pad2(dt.hour))
        .replaceAll('mm', _pad2(dt.minute))
        .replaceAll('ss', _pad2(dt.second));
  }

  static String _formatPhpStyle(DateTime dt, String pattern) {
    final buf = StringBuffer();
    for (var i = 0; i < pattern.length; i++) {
      final ch = pattern[i];
      switch (ch) {
        case 'Y':
          buf.write(_pad4(dt.year));
        case 'm':
          buf.write(_pad2(dt.month));
        case 'd':
          buf.write(_pad2(dt.day));
        case 'H':
          buf.write(_pad2(dt.hour));
        case 'M':
          buf.write(_pad2(dt.minute));
        case 'S':
          buf.write(_pad2(dt.second));
        default:
          buf.write(ch);
      }
    }
    return buf.toString();
  }

  static String _pad2(int value) => value.toString().padLeft(2, '0');
  static String _pad4(int value) => value.toString().padLeft(4, '0');
}
