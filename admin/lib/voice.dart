import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// Speech to text by the phone's own speech service, in English or Urdu. The owner reads the text before it is sent.
class Voice {
  Voice._();
  static final I = Voice._();
  static const _langKey = 'voice_ur';
  static const longest = Duration(seconds: 45);

  final _stt = SpeechToText();
  final listening = ValueNotifier(false);
  final urdu = ValueNotifier(false);
  bool _ready = false;
  void Function(String problem)? _onProblem;

  Future<void> load() async => urdu.value = (await SharedPreferences.getInstance()).getBool(_langKey) ?? false;

  Future<void> setUrdu(bool v) async {
    urdu.value = v;
    await stop();
    await (await SharedPreferences.getInstance()).setBool(_langKey, v);
  }

  /// Listens until a pause of 4 seconds, [longest], or [stop]. [onText] gets the words so far.
  Future<void> start(void Function(String text) onText, void Function(String problem) onProblem) async {
    _onProblem = onProblem;
    try {
      _ready = _ready || await _stt.initialize(onStatus: (s) => listening.value = s == SpeechToText.listeningStatus, onError: (e) => _failed(e.errorMsg));
      if (!_ready) {
        onProblem(await _stt.hasPermission
            ? 'This phone has no speech service. Install or switch on "Speech Services by Google" in the Play Store.'
            : 'Allow the microphone for EcoSafar Admin in the phone\'s settings.');
        return;
      }
      await _stt.listen(
        onResult: (r) => onText(r.recognizedWords),
        listenOptions: SpeechListenOptions(
            localeId: urdu.value ? 'ur_PK' : 'en_US', listenFor: longest, pauseFor: const Duration(seconds: 4), listenMode: ListenMode.dictation, cancelOnError: true),
      );
    } catch (e) {
      debugPrint('ADMIN: voice $e');
      listening.value = false;
      onProblem('Voice input does not work on this phone.');
    }
  }

  void _failed(String code) {
    listening.value = false;
    _onProblem?.call(switch (code) {
      'error_no_match' || 'error_speech_timeout' => 'Nothing was heard. Tap the microphone and speak again.',
      'error_network' || 'error_network_timeout' || 'error_server' => 'Voice input needs internet.',
      'error_permission' => 'Allow the microphone for EcoSafar Admin in the phone\'s settings.',
      'error_language_not_supported' || 'error_language_unavailable' => 'This phone does not have this language for voice input yet. Add it in the settings of "Speech Services by Google".',
      _ => 'Voice input stopped. Try again.',
    });
  }

  Future<void> stop() async {
    if (_ready) await _stt.stop();
    listening.value = false;
  }

  /// The page is closed: words that still arrive are thrown away.
  void leave() {
    _onProblem = null;
    if (_ready) _stt.cancel();
    listening.value = false;
  }
}
