import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:xml/xml_events.dart';

import '../models/epg_program.dart';

/// Result summary emitted after streaming an XMLTV document.
class XmltvParseSummary {
  const XmltvParseSummary({
    required this.channelCount,
    required this.programCount,
    required this.skippedOutOfWindowCount,
  });

  final int channelCount;
  final int programCount;
  final int skippedOutOfWindowCount;
}

/// Memory-efficient SAX streaming XMLTV parser.
///
/// Auto-detects gzip magic bytes (`0x1f, 0x8b`) or honors [isGzipped],
/// handles self-closing XML tags cleanly, and flushes parsed rows in batches
/// so memory stays O(batchSize) even for 50MB+ XMLTV guides.
class StreamingXmltvParser {
  const StreamingXmltvParser._();

  static final RegExp _xmltvDatePattern = RegExp(
    r'^(\d{4})(\d{2})(\d{2})(\d{2})(\d{2})(\d{2})(?:\s*([+-])(\d{2})(\d{2}))?',
  );

  /// Parses an XMLTV `yyyyMMddHHmmss +0800` timestamp into UTC [DateTime].
  ///
  /// When the timestamp omits an explicit timezone offset, [defaultOffset]
  /// (defaulting to `DateTime.now().timeZoneOffset`) is subtracted so local
  /// Chinese XMLTV feeds do not shift by 8 hours.
  static DateTime? parseXmltvDate(String? raw, {Duration? defaultOffset}) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    final match = _xmltvDatePattern.firstMatch(trimmed);
    if (match == null) return null;
    final year = int.parse(match.group(1)!);
    final month = int.parse(match.group(2)!);
    final day = int.parse(match.group(3)!);
    final hour = int.parse(match.group(4)!);
    final minute = int.parse(match.group(5)!);
    final second = int.parse(match.group(6)!);

    var utc = DateTime.utc(year, month, day, hour, minute, second);
    final sign = match.group(7);
    if (sign != null) {
      final offsetHours = int.parse(match.group(8)!);
      final offsetMinutes = int.parse(match.group(9)!);
      final offset = Duration(hours: offsetHours, minutes: offsetMinutes);
      // Convert local-with-offset to UTC: e.g. +0800 means subtract 8 hours.
      utc = sign == '+' ? utc.subtract(offset) : utc.add(offset);
    } else {
      utc = utc.subtract(defaultOffset ?? DateTime.now().timeZoneOffset);
    }
    return utc;
  }

  /// Streams bytes from [byteStream] and emits batched channels and programs.
  static Future<XmltvParseSummary> parseStream({
    required Stream<List<int>> byteStream,
    required int subscriptionId,
    required Future<void> Function(List<EpgChannel> channels) onChannelBatch,
    required Future<void> Function(List<EpgProgram> programs) onProgramBatch,
    bool? isGzipped,
    int batchSize = 500,
    int retentionDays = 8,
    int lookaheadDays = 2,
    Duration? defaultTimezoneOffset,
    DateTime? nowUtc,
  }) async {
    final referenceNow = (nowUtc ?? DateTime.now()).toUtc();
    final minEndUtc = referenceNow.subtract(Duration(days: retentionDays));
    final maxStartUtc = referenceNow.add(Duration(days: lookaheadDays));

    final decodedStream = await _maybeDecompress(byteStream, isGzipped: isGzipped);
    final textStream = decodedStream.transform(const Utf8Decoder(allowMalformed: true));

    final channelBatch = <EpgChannel>[];
    final programBatch = <EpgProgram>[];
    var channelCount = 0;
    var programCount = 0;
    var skippedCount = 0;

    // Parser state
    var inChannel = false;
    var inDisplayName = false;
    String channelId = '';
    String channelIcon = '';
    final displayNames = <String>[];

    var inProgramme = false;
    var inTitle = false;
    var inDesc = false;
    String progChannelId = '';
    DateTime? progStart;
    DateTime? progEnd;
    final titleBuf = StringBuffer();
    final descBuf = StringBuffer();
    var textBuf = StringBuffer();

    Future<void> flushChannels() async {
      if (channelBatch.isEmpty) return;
      final copy = List<EpgChannel>.from(channelBatch);
      channelBatch.clear();
      await onChannelBatch(copy);
    }

    Future<void> flushPrograms() async {
      if (programBatch.isEmpty) return;
      final copy = List<EpgProgram>.from(programBatch);
      programBatch.clear();
      await onProgramBatch(copy);
    }

    String attrValue(List<XmlEventAttribute> attrs, String name) {
      for (final a in attrs) {
        if (a.localName == name || a.name == name) return a.value;
      }
      return '';
    }

    final eventsStream = textStream
        .toXmlEvents()
        .normalizeEvents();

    await for (final eventList in eventsStream) {
      for (final event in eventList) {
        if (event is XmlStartElementEvent) {
          final tag = event.name;
          if (tag == 'channel') {
            if (!event.isSelfClosing) {
              inChannel = true;
              channelId = attrValue(event.attributes, 'id').trim();
              channelIcon = '';
              displayNames.clear();
            } else {
              final id = attrValue(event.attributes, 'id').trim();
              if (id.isNotEmpty) {
                channelBatch.add(EpgChannel(epgId: id, displayNames: const []));
                channelCount++;
                if (channelBatch.length >= batchSize) await flushChannels();
              }
            }
          } else if (inChannel && tag == 'display-name') {
            if (!event.isSelfClosing) {
              inDisplayName = true;
              textBuf = StringBuffer();
            }
          } else if (inChannel && tag == 'icon') {
            final src = attrValue(event.attributes, 'src').trim();
            if (src.isNotEmpty) channelIcon = src;
          } else if (tag == 'programme') {
            if (!event.isSelfClosing) {
              inProgramme = true;
              progChannelId = attrValue(event.attributes, 'channel').trim();
              progStart = parseXmltvDate(
                attrValue(event.attributes, 'start'),
                defaultOffset: defaultTimezoneOffset,
              );
              progEnd = parseXmltvDate(
                attrValue(event.attributes, 'stop'),
                defaultOffset: defaultTimezoneOffset,
              );
              titleBuf.clear();
              descBuf.clear();
            }
          } else if (inProgramme && tag == 'title') {
            if (!event.isSelfClosing) {
              inTitle = true;
              textBuf = StringBuffer();
            }
          } else if (inProgramme && tag == 'desc') {
            if (!event.isSelfClosing) {
              inDesc = true;
              textBuf = StringBuffer();
            }
          }
        } else if (event is XmlTextEvent) {
          if (inDisplayName || inTitle || inDesc) {
            textBuf.write(event.value);
          }
        } else if (event is XmlCDATAEvent) {
          if (inDisplayName || inTitle || inDesc) {
            textBuf.write(event.value);
          }
        } else if (event is XmlEndElementEvent) {
          final tag = event.name;
          if (inDisplayName && tag == 'display-name') {
            inDisplayName = false;
            final val = textBuf.toString().trim();
            if (val.isNotEmpty && !displayNames.contains(val)) {
              displayNames.add(val);
            }
          } else if (inChannel && tag == 'channel') {
            inChannel = false;
            inDisplayName = false;
            if (channelId.isNotEmpty) {
              channelBatch.add(
                EpgChannel(
                  epgId: channelId,
                  displayNames: List<String>.unmodifiable(displayNames),
                  iconUrl: channelIcon,
                ),
              );
              channelCount++;
              if (channelBatch.length >= batchSize) await flushChannels();
            }
          } else if (inTitle && tag == 'title') {
            inTitle = false;
            if (titleBuf.isEmpty) {
              titleBuf.write(textBuf.toString().trim());
            }
          } else if (inDesc && tag == 'desc') {
            inDesc = false;
            if (descBuf.isEmpty) {
              descBuf.write(textBuf.toString().trim());
            }
          } else if (inProgramme && tag == 'programme') {
            inProgramme = false;
            inTitle = false;
            inDesc = false;
            final start = progStart;
            final end = progEnd;
            if (progChannelId.isNotEmpty && start != null && end != null && end.isAfter(start)) {
              if (end.isBefore(minEndUtc) || start.isAfter(maxStartUtc)) {
                skippedCount++;
              } else {
                final title = titleBuf.toString().trim();
                programBatch.add(
                  EpgProgram(
                    subscriptionId: subscriptionId,
                    epgChannelId: progChannelId,
                    title: title.isEmpty ? '未知节目' : title,
                    description: descBuf.toString().trim(),
                    startUtc: start,
                    endUtc: end,
                  ),
                );
                programCount++;
                if (programBatch.length >= batchSize) await flushPrograms();
              }
            } else {
              skippedCount++;
            }
          }
        }
      }
    }

    await flushChannels();
    await flushPrograms();

    return XmltvParseSummary(
      channelCount: channelCount,
      programCount: programCount,
      skippedOutOfWindowCount: skippedCount,
    );
  }

  static Future<Stream<List<int>>> _maybeDecompress(
    Stream<List<int>> source, {
    bool? isGzipped,
  }) async {
    if (isGzipped == true) {
      return source.transform(gzip.decoder);
    }
    if (isGzipped == false) {
      return source;
    }

    final iterator = StreamIterator<List<int>>(source);
    final header = <int>[];
    while (header.length < 2 && await iterator.moveNext()) {
      header.addAll(iterator.current);
    }
    final isGzip = header.length >= 2 && header[0] == 0x1f && header[1] == 0x8b;

    Stream<List<int>> replayed() async* {
      if (header.isNotEmpty) {
        yield Uint8List.fromList(header);
      }
      while (await iterator.moveNext()) {
        yield iterator.current;
      }
      await iterator.cancel();
    }

    return isGzip ? replayed().transform(gzip.decoder) : replayed();
  }
}
