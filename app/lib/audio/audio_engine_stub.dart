import 'audio_manager.dart';

/// Non-web engine: silent for now. Web (the primary surface) uses
/// Web Audio synthesis; when the APK becomes primary, swap in a
/// native engine (e.g. flutter_soloud + bundled assets, or platform
/// synth) behind this same interface — no game code changes.
/// TODO(apk-audio): native synthesized playback.
class _SilentEngine implements AudioEngine {
  @override
  void unlock() {}

  @override
  void play(SoundRecipe recipe) {}
}

AudioEngine createAudioEngine() => _SilentEngine();
