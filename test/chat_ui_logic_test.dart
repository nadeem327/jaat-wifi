import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:exp/chat_ui_logic.dart';

void main() {
  group('scroll intent', () {
    test('initial open jumps to latest even when no new message detected', () {
      final intent = decideScrollIntent(
        initialJumpDone: false,
        appendedNewMessage: false,
        prependedOlderMessage: false,
        userNearBottom: false,
        historyJustLoaded: false,
      );
      expect(intent, ChatScrollIntent.jumpToLatest);
    });

    test('prepending older history preserves anchor instead of jumping down', () {
      final intent = decideScrollIntent(
        initialJumpDone: true,
        appendedNewMessage: false,
        prependedOlderMessage: true,
        userNearBottom: false,
        historyJustLoaded: false,
      );
      expect(intent, ChatScrollIntent.preserveAnchor);
    });

    test('appended message jumps only when user is already near bottom', () {
      expect(
        decideScrollIntent(
          initialJumpDone: true,
          appendedNewMessage: true,
          prependedOlderMessage: false,
          userNearBottom: true,
          historyJustLoaded: false,
        ),
        ChatScrollIntent.jumpToLatest,
      );
      expect(
        decideScrollIntent(
          initialJumpDone: true,
          appendedNewMessage: true,
          prependedOlderMessage: false,
          userNearBottom: false,
          historyJustLoaded: false,
        ),
        ChatScrollIntent.none,
      );
    });

    test('history load does not yank a user who is reading older messages', () {
      expect(
        decideScrollIntent(
          initialJumpDone: true,
          appendedNewMessage: false,
          prependedOlderMessage: false,
          userNearBottom: false,
          historyJustLoaded: true,
        ),
        ChatScrollIntent.none,
      );
    });
  });

  group('day separator', () {
    test('does not show separator for same calendar day', () {
      final a = DateTime(2026, 10, 5, 10).millisecondsSinceEpoch;
      final b = DateTime(2026, 10, 5, 22).millisecondsSinceEpoch;
      expect(sameCalendarDay(a, b), isTrue);
    });

    test('shows separator when day-of-month matches but month differs', () {
      final a = DateTime(2026, 10, 5).millisecondsSinceEpoch;
      final b = DateTime(2026, 11, 5).millisecondsSinceEpoch;
      expect(sameCalendarDay(a, b), isFalse);
    });
  });

  group('voice elapsed time', () {
    test('paused interval is excluded from elapsed and send duration', () {
      final t = VoiceElapsed(startMs: 1000);
      expect(t.elapsedMs(2500), 1500);
      t.pause(2500);
      expect(t.elapsedMs(6000), 1500);
      t.resume(6000);
      expect(t.elapsedMs(7000), 2500);
      expect(formatVoiceTime(t.elapsedMs(7000)), '0:02');
    });

    test('double pause and resume do not double count paused time', () {
      final t = VoiceElapsed(startMs: 0);
      t.pause(1000);
      t.pause(1500);
      t.resume(3000);
      t.resume(3500);
      expect(t.elapsedMs(4000), 2000);
    });
  });

  group('voice drag thresholds', () {
    test('hints appear before commit thresholds', () {
      expect(kLockHintThresholdDy > kLockThresholdDy, isTrue);
      expect(kCancelHintThresholdDx > kCancelThresholdDx, isTrue);
      final d = voiceDragDecision(dx: -100, dy: -20);
      expect(d.lock, isFalse);
      expect(d.cancel, isTrue);
    });

    test('lock wins over cancel when both thresholds are crossed', () {
      final d = voiceDragDecision(dx: -100, dy: -100);
      expect(d.lock, isTrue);
      expect(d.cancel, isFalse);
    });
  });

  group('voice playback', () {
    test('seek only works on the bubble that owns the player', () {
      expect(
        voiceSeekMs(
          isThis: false,
          durationMs: 10000,
          dx: 50,
          width: 100,
        ),
        isNull,
      );
      expect(
        voiceSeekMs(isThis: true, durationMs: 10000, dx: 50, width: 100),
        5000,
      );
      expect(
        voiceSeekMs(isThis: true, durationMs: 10000, dx: 500, width: 100),
        10000,
      );
    });

    test('paused bubble shows its last position, not full duration', () {
      expect(
        voiceDisplayDuration(
          isThis: true,
          position: const Duration(seconds: 7),
          duration: const Duration(seconds: 30),
        ),
        const Duration(seconds: 7),
      );
      expect(
        voiceDisplayDuration(
          isThis: false,
          position: const Duration(seconds: 7),
          duration: const Duration(seconds: 30),
        ),
        const Duration(seconds: 30),
      );
    });
  });

  group('voice hold visuals', () {
    test('bubble grows only while holding, not when locked or idle', () {
      expect(voiceMicScale(recording: false, locked: false), 1.0);
      expect(voiceMicScale(recording: true, locked: false), kVoiceBubbleHoldScale);
      expect(voiceMicScale(recording: true, locked: true), 1.0);
    });

    test('slide hints are explicit and lock wins over delete', () {
      expect(voiceHintText(lock: true, cancel: true), 'Slide up to lock');
      expect(voiceHintText(lock: false, cancel: true), 'Slide to delete');
      expect(voiceHintText(lock: false, cancel: false), isEmpty);
    });

    test('animation duration matches Element-style 300ms', () {
      expect(kVoiceBubbleAnimMs, 300);
    });
  });

  group('files and attachments', () {
    test('deleteFileQuietly removes an existing file and tolerates missing', () async {
      final dir = await Directory.systemTemp.createTemp('hermes_chat_test');
      final f = File('${dir.path}/voice.m4a');
      await f.writeAsBytes([1, 2, 3]);
      expect(await deleteFileQuietly(f.path), isTrue);
      expect(await deleteFileQuietly(f.path), isFalse);
      await dir.delete(recursive: true);
    });

    test('image attachment content uses Matrix m.image shape', () {
      final content = imageAttachmentContent(
        uri: 'mxc://example/abc',
        name: 'photo.jpg',
        bytes: 1234,
        mime: 'image/jpeg',
      );
      expect(content['msgtype'], 'm.image');
      expect(content['body'], 'photo.jpg');
      expect(content['url'], 'mxc://example/abc');
      expect(content['info']['mimetype'], 'image/jpeg');
      expect(content['info']['size'], 1234);
    });

    test('mime type inferred from common image extensions', () {
      expect(mimeForAttachment('a.PNG'), 'image/png');
      expect(mimeForAttachment('a.jpeg'), 'image/jpeg');
      expect(mimeForAttachment('a.webp'), 'image/webp');
      expect(mimeForAttachment('a.unknown'), 'application/octet-stream');
    });

    test('video and document mime types', () {
      expect(mimeForAttachment('clip.mp4'), 'video/mp4');
      expect(mimeForAttachment('clip.webm'), 'video/webm');
      expect(mimeForAttachment('doc.pdf'), 'application/pdf');
      expect(mimeForAttachment('sheet.xlsx'),
          'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
    });

    test('video attachment content carries msgtype and info', () {
      final c = videoAttachmentContent(
        uri: 'mxc://example/v',
        name: 'clip.mp4',
        bytes: 99,
        mime: 'video/mp4',
        durationMs: 5000,
      );
      expect(c['msgtype'], 'm.video');
      expect(c['info']['duration'], 5000);
    });

    test('file attachment content carries msgtype m.file', () {
      final c = fileAttachmentContent(
        uri: 'mxc://example/f',
        name: 'a.pdf',
        bytes: 10,
        mime: 'application/pdf',
      );
      expect(c['msgtype'], 'm.file');
      expect(c['body'], 'a.pdf');
    });

    test('size guard rejects empty and oversized files', () {
      expect(attachmentSizeError(0), isNotNull);
      expect(attachmentSizeError(kMaxAttachmentBytes + 1), isNotNull);
      expect(attachmentSizeError(1024), isNull);
    });
  });

  group('reply', () {
    test('relates_to is built for the original event', () {
      final rel = replyRelatesTo('\$evt1');
      expect(rel['rel_type'], 'm.in_reply_to');
      expect(rel['event_id'], '\$evt1');
    });

    test('quote prefix marks every line of the original', () {
      final r = ReplyRef(eventId: 'e', sender: '@a:x', body: 'line1\nline2');
      expect(replyBodyPrefix(r), '> <@a:x> line1\n> line2\n\n');
    });

    test('reply ref is read back from content', () {
      final ref = replyRefFromContent({
        'm.relates_to': {'rel_type': 'm.in_reply_to', 'event_id': 'e'}
      });
      expect(ref?.eventId, 'e');
      expect(replyRefFromContent({'msgtype': 'm.text'}), isNull);
    });
  });

  group('typing policy', () {
    test('empty input stops an active typing session', () {
      expect(
        nextTypingAction(
            text: '', nowMs: 1000, lastSentMs: 0, active: true, idleMs: 0),
        TypingAction.stop,
      );
    });

    test('empty input does nothing when already off', () {
      expect(
        nextTypingAction(
            text: '', nowMs: 1000, lastSentMs: 0, active: false, idleMs: 0),
        TypingAction.none,
      );
    });

    test('first keystroke starts typing', () {
      expect(
        nextTypingAction(
            text: 'h', nowMs: 1000, lastSentMs: 0, active: false, idleMs: 0),
        TypingAction.start,
      );
    });

    test('long pause stops typing', () {
      expect(
        nextTypingAction(
            text: 'h', nowMs: 9000, lastSentMs: 0, active: true, idleMs: 5000),
        TypingAction.stop,
      );
    });

    test('keepAlive after 4s, nothing before that', () {
      expect(
        nextTypingAction(
            text: 'he', nowMs: 5000, lastSentMs: 0, active: true, idleMs: 10),
        TypingAction.keepAlive,
      );
      expect(
        nextTypingAction(
            text: 'he', nowMs: 2000, lastSentMs: 0, active: true, idleMs: 10),
        TypingAction.none,
      );
    });
  });
}
