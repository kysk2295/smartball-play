import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// 한 번 듣기. 시험에서는 가짜 귀로 바꾼다.
abstract class Ears {
  /// 말이 끝날 때까지 듣는다. 아무 말이 없었으면 '', 마이크를 쓸 수 없으면 null.
  Future<String?> hear(
      {required ValueChanged<String> onWords,
      required ValueChanged<double> onLevel});

  /// 지금까지 들은 말로 끝낸다 ("다 말했어").
  Future<void> finish();

  /// 들은 말을 버린다.
  void cancel();
}

/// 아이폰 음성 인식.
class PhoneEars implements Ears {
  /// 말을 꺼낼 때까지 기다리는 시간. 공이 물어본 뒤 생각할 틈을 준다.
  static const toStart = Duration(seconds: 7);

  /// 말하다가 이만큼 조용하면 끝난 것으로 본다.
  static const toEnd = Duration(milliseconds: 1500);

  final _stt = SpeechToText();
  Completer<String?>? _job;
  String _words = '';
  Timer? _quiet;

  @override
  Future<String?> hear(
      {required ValueChanged<String> onWords,
      required ValueChanged<double> onLevel}) async {
    cancel();
    final job = _job = Completer<String?>();
    _words = '';
    try {
      if (!await _stt.initialize()) {
        _end(job, null);
        return job.future;
      }
      if (_job != job) return job.future;
      var on = false; // 앞에 듣던 것의 늦은 "끝" 알림은 무시한다
      _stt.statusListener = (s) {
        if (s == SpeechToText.listeningStatus) {
          on = true;
        } else if (on && _job == job) {
          unawaited(finish());
        }
      };
      _stt.errorListener = (e) {
        if (_job != job) return;
        if (e.errorMsg.contains('permission')) {
          _end(job, null);
          unawaited(_stt.cancel());
        } else {
          unawaited(finish());
        }
      };
      await _stt.listen(
        onResult: (r) {
          if (_job != job) return;
          if (r.recognizedWords != _words && r.recognizedWords.isNotEmpty) {
            _words = r.recognizedWords;
            onWords(_words);
            _wait(toEnd);
          }
          if (r.finalResult) unawaited(finish());
        },
        // iOS: 대략 -50(조용)~0(큼) dB
        onSoundLevelChange: (db) {
          if (_job == job) onLevel(((db + 50) / 45).clamp(0.0, 1.0));
        },
        // 조용한 시간은 여기서 직접 잰다 (패키지의 pauseFor는 길게 말할수록 짧아진다)
        listenOptions: SpeechListenOptions(
          localeId: 'ko_KR',
          listenFor: const Duration(seconds: 40),
          partialResults: true,
          cancelOnError: true,
        ),
      );
      if (_job == job && _words.isEmpty) _wait(toStart);
    } catch (_) {
      _end(job, '');
    }
    return job.future;
  }

  void _wait(Duration d) {
    _quiet?.cancel();
    _quiet = Timer(d, finish);
  }

  void _end(Completer<String?> job, String? words) {
    if (_job == job) {
      _job = null;
      _quiet?.cancel();
    }
    if (!job.isCompleted) job.complete(words);
  }

  @override
  Future<void> finish() async {
    final job = _job;
    if (job == null) return;
    _quiet?.cancel();
    try {
      await _stt.stop();
    } catch (_) {}
    _end(job, _words.trim());
  }

  @override
  void cancel() {
    final job = _job;
    if (job == null) return;
    _end(job, '');
    unawaited(_stt.cancel());
  }
}
