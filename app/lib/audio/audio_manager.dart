import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'audio_engine_stub.dart'
    if (dart.library.js_interop) 'audio_engine_web.dart';

/// Centralized, right-sized game audio.
///
/// STANDING RULE — sound/animation sync: a sound is fired by the same
/// code that starts its animation, never by a separate timer or by
/// guessing from state changes.
///  * Own optimistic action: sound on tap, the frame the animation
///    starts (Uno flight start, dice tumble start, chess slide start).
///  * Opponent/bot action: sound when their animation starts on the
///    broadcast — including queued animations (each Uno penalty card
///    sounds at its own flight start; dice land sounds at settle).
///  * Sounds that must wait for an animation to finish (your-turn ding,
///    win/lose) go through [playAfterAnimations]: renderers register
///    running animations with [beginAnimation]/[endAnimation], and the
///    queued sound plays the moment the last one settles.
///  * Optimistic vs server-confirm duplicates are suppressed by
///    dedupe keys (moveSeq / event identity); reconnect state recovery
///    must not replay historical sounds — callers only fire on live
///    transitions/animations, never on first load.
///
/// Sounds are synthesized (oscillators + filtered noise) — no asset
/// files. Web is the primary surface (Web Audio); other platforms get
/// a silent engine behind the same interface until a native engine
/// (e.g. flutter_soloud + assets) is worth it. Audio must never block
/// or break gameplay: every entry point swallows errors.
enum AudioEvent {
  buttonTap,
  cardPlay,
  cardDraw,
  cardPenalty,
  wildCard,
  unoCall,
  diceRoll,
  diceLand,
  tokenMove,
  tokenCapture,
  pieceMove,
  pieceCapture,
  check,
  discDrop,
  discPlace,
  discFlip,
  lineDraw,
  boxClaim,
  shotFire,
  shotSplash,
  shotHit,
  shipSunk,
  extraTurn,
  markPlace,
  submitPop,
  votePop,
  phaseChange,
  yourTurn,
  win,
  lose,
  draw,
  join,
  messagePop,
}

/// One oscillator blip in a synthesized sound.
class Tone {
  final double freq;
  final double? freqEnd;
  final int startMs;
  final int durMs;
  final String type; // sine | triangle | square | sawtooth
  final double gain;
  const Tone(this.freq,
      {this.freqEnd,
      this.startMs = 0,
      this.durMs = 120,
      this.type = 'sine',
      this.gain = 0.5});
}

/// One filtered-noise burst (whooshes, rattles, thocks).
class NoiseBurst {
  final int startMs;
  final int durMs;
  final double filterFreq;
  final double? filterFreqEnd;
  final String filterType; // bandpass | lowpass | highpass
  final double q;
  final double gain;
  const NoiseBurst(
      {this.startMs = 0,
      this.durMs = 150,
      this.filterFreq = 1200,
      this.filterFreqEnd,
      this.filterType = 'bandpass',
      this.q = 0.9,
      this.gain = 0.5});
}

/// A synthesized sound: tones + noise scheduled together, plus the
/// manager-side limits that keep repetitive sounds tasteful.
class SoundRecipe {
  final List<Tone> tones;
  final List<NoiseBurst> noises;
  final double gain;
  final int cooldownMs;
  final int maxConcurrent;
  const SoundRecipe({
    this.tones = const [],
    this.noises = const [],
    this.gain = 0.6,
    this.cooldownMs = 60,
    this.maxConcurrent = 3,
  });

  int get durationMs {
    var end = 0;
    for (final t in tones) {
      if (t.startMs + t.durMs > end) end = t.startMs + t.durMs;
    }
    for (final n in noises) {
      if (n.startMs + n.durMs > end) end = n.startMs + n.durMs;
    }
    return end;
  }
}

/// Playback backend. Implementations must never throw.
abstract interface class AudioEngine {
  /// Create/resume the output context. Called on user gestures so
  /// browser autoplay policies (and iOS) allow sound afterwards.
  void unlock();
  void play(SoundRecipe recipe);
}

/// Semantic event -> synthesized recipe. Gains are relative; the
/// engine applies a subtle master gain (~0.5) on top.
const Map<AudioEvent, SoundRecipe> soundRecipes = {
  AudioEvent.buttonTap: SoundRecipe(
    tones: [Tone(660, durMs: 45, type: 'triangle', gain: 0.35)],
    gain: 0.35,
    cooldownMs: 70,
  ),
  // Card whoosh: bandpass noise sweeping up, soft landing tick.
  AudioEvent.cardPlay: SoundRecipe(
    noises: [
      NoiseBurst(durMs: 260, filterFreq: 700, filterFreqEnd: 2600, gain: 0.8),
      NoiseBurst(
          startMs: 210,
          durMs: 70,
          filterFreq: 900,
          filterType: 'lowpass',
          gain: 0.5),
    ],
    gain: 0.55,
    cooldownMs: 120,
  ),
  AudioEvent.cardDraw: SoundRecipe(
    noises: [
      NoiseBurst(durMs: 200, filterFreq: 1800, filterFreqEnd: 800, gain: 0.6),
    ],
    gain: 0.45,
    cooldownMs: 120,
  ),
  // Penalty card: lower, heavier whoosh per card.
  AudioEvent.cardPenalty: SoundRecipe(
    noises: [
      NoiseBurst(durMs: 220, filterFreq: 500, filterFreqEnd: 1500, gain: 0.85),
    ],
    tones: [Tone(196, durMs: 110, type: 'triangle', gain: 0.3)],
    gain: 0.55,
    cooldownMs: 150,
  ),
  AudioEvent.wildCard: SoundRecipe(
    noises: [
      NoiseBurst(durMs: 300, filterFreq: 800, filterFreqEnd: 3400, gain: 0.8),
    ],
    tones: [
      Tone(880, startMs: 120, durMs: 140, type: 'triangle', gain: 0.35),
      Tone(1318, startMs: 220, durMs: 180, type: 'triangle', gain: 0.3),
    ],
    gain: 0.55,
    cooldownMs: 200,
  ),
  AudioEvent.unoCall: SoundRecipe(
    tones: [
      Tone(784, durMs: 130, type: 'square', gain: 0.22),
      Tone(1046, startMs: 120, durMs: 220, type: 'square', gain: 0.22),
    ],
    gain: 0.6,
    cooldownMs: 800,
    maxConcurrent: 1,
  ),
  // Dice rattle: irregular noise ticks across the 1.5s tumble,
  // thinning out as the die settles (land sound is separate).
  AudioEvent.diceRoll: SoundRecipe(
    noises: [
      NoiseBurst(durMs: 45, filterFreq: 2400, q: 1.4, gain: 0.7),
      NoiseBurst(startMs: 90, durMs: 40, filterFreq: 1900, q: 1.4, gain: 0.6),
      NoiseBurst(startMs: 190, durMs: 45, filterFreq: 2700, q: 1.4, gain: 0.65),
      NoiseBurst(startMs: 310, durMs: 40, filterFreq: 1700, q: 1.4, gain: 0.55),
      NoiseBurst(startMs: 460, durMs: 45, filterFreq: 2300, q: 1.4, gain: 0.6),
      NoiseBurst(startMs: 640, durMs: 40, filterFreq: 1800, q: 1.4, gain: 0.5),
      NoiseBurst(startMs: 850, durMs: 45, filterFreq: 2100, q: 1.4, gain: 0.5),
      NoiseBurst(
          startMs: 1080, durMs: 40, filterFreq: 1600, q: 1.4, gain: 0.45),
      NoiseBurst(startMs: 1290, durMs: 40, filterFreq: 1900, q: 1.4, gain: 0.4),
    ],
    gain: 0.5,
    cooldownMs: 500,
    maxConcurrent: 1,
  ),
  AudioEvent.diceLand: SoundRecipe(
    noises: [
      NoiseBurst(durMs: 70, filterFreq: 700, filterType: 'lowpass', gain: 0.9),
    ],
    tones: [Tone(180, freqEnd: 120, durMs: 90, gain: 0.5)],
    gain: 0.6,
    cooldownMs: 300,
    maxConcurrent: 1,
  ),
  AudioEvent.tokenMove: SoundRecipe(
    noises: [
      NoiseBurst(durMs: 35, filterFreq: 1500, q: 1.6, gain: 0.55),
    ],
    gain: 0.4,
    cooldownMs: 70,
    maxConcurrent: 2,
  ),
  AudioEvent.tokenCapture: SoundRecipe(
    tones: [Tone(520, freqEnd: 180, durMs: 180, type: 'triangle', gain: 0.6)],
    noises: [
      NoiseBurst(durMs: 90, filterFreq: 1000, filterType: 'lowpass', gain: 0.7),
    ],
    gain: 0.65,
    cooldownMs: 300,
    maxConcurrent: 1,
  ),
  // Chess thock: short low sine + woody noise knock.
  AudioEvent.pieceMove: SoundRecipe(
    tones: [Tone(220, freqEnd: 150, durMs: 90, gain: 0.7)],
    noises: [
      NoiseBurst(durMs: 55, filterFreq: 800, filterType: 'lowpass', gain: 0.6),
    ],
    gain: 0.6,
    cooldownMs: 150,
  ),
  AudioEvent.pieceCapture: SoundRecipe(
    tones: [
      Tone(180, freqEnd: 110, durMs: 130, gain: 0.8),
      Tone(340, startMs: 40, durMs: 90, type: 'triangle', gain: 0.4),
    ],
    noises: [
      NoiseBurst(durMs: 90, filterFreq: 650, filterType: 'lowpass', gain: 0.85),
    ],
    gain: 0.65,
    cooldownMs: 200,
  ),
  AudioEvent.check: SoundRecipe(
    tones: [
      Tone(988, durMs: 120, type: 'triangle', gain: 0.4),
      Tone(988, startMs: 160, durMs: 160, type: 'triangle', gain: 0.4),
    ],
    gain: 0.55,
    cooldownMs: 600,
    maxConcurrent: 1,
  ),
  AudioEvent.discDrop: SoundRecipe(
    noises: [
      NoiseBurst(durMs: 60, filterFreq: 1100, filterType: 'lowpass', gain: 0.7),
    ],
    tones: [Tone(300, freqEnd: 190, durMs: 80, type: 'triangle', gain: 0.45)],
    gain: 0.55,
    cooldownMs: 150,
  ),
  // Reversi disc thock: woody knock as the disc lands on the felt.
  AudioEvent.discPlace: SoundRecipe(
    tones: [Tone(190, freqEnd: 120, durMs: 95, gain: 0.75)],
    noises: [
      NoiseBurst(durMs: 60, filterFreq: 750, filterType: 'lowpass', gain: 0.7),
    ],
    gain: 0.6,
    cooldownMs: 150,
  ),
  // One flipped disc: short bright tick. Cooldown stays under the 80ms
  // flip stagger so every disc in the wave ticks in sync with its flip.
  AudioEvent.discFlip: SoundRecipe(
    tones: [Tone(920, freqEnd: 1240, durMs: 45, type: 'triangle', gain: 0.32)],
    noises: [
      NoiseBurst(durMs: 35, filterFreq: 2600, q: 1.3, gain: 0.4),
    ],
    gain: 0.45,
    cooldownMs: 50,
    maxConcurrent: 4,
  ),
  // Dots and Boxes pencil scratch: bandpass noise sweeping down as
  // the edge draws from dot to dot, with a soft pop as it lands.
  AudioEvent.lineDraw: SoundRecipe(
    noises: [
      NoiseBurst(
          durMs: 190,
          filterFreq: 2600,
          filterFreqEnd: 1100,
          q: 1.1,
          gain: 0.65),
      NoiseBurst(
          startMs: 170,
          durMs: 55,
          filterFreq: 900,
          filterType: 'lowpass',
          gain: 0.45),
    ],
    gain: 0.5,
    cooldownMs: 120,
  ),
  // Box claimed: bright two-note chime synced to the fill pop.
  // Cooldown stays under the 90ms double-box stagger so each box
  // in a double claim chimes with its own pop.
  AudioEvent.boxClaim: SoundRecipe(
    tones: [
      Tone(784, durMs: 120, type: 'triangle', gain: 0.42),
      Tone(1046, startMs: 85, durMs: 190, type: 'triangle', gain: 0.42),
    ],
    gain: 0.55,
    cooldownMs: 80,
    maxConcurrent: 2,
  ),
  // Extra turn ding: queued behind the draw/fill animation so it
  // lands with the settled board (see playAfterAnimations).
  AudioEvent.extraTurn: SoundRecipe(
    tones: [
      Tone(1046, durMs: 110, type: 'sine', gain: 0.4),
      Tone(1318, startMs: 100, durMs: 200, type: 'sine', gain: 0.4),
    ],
    gain: 0.5,
    cooldownMs: 500,
    maxConcurrent: 1,
  ),

  // Battleship shell whoosh: bandpass noise sweeping down with a
  // falling whistle, fired the frame the shot animation starts.
  AudioEvent.shotFire: SoundRecipe(
    noises: [
      NoiseBurst(
          durMs: 340,
          filterFreq: 3200,
          filterFreqEnd: 700,
          q: 1.2,
          gain: 0.75),
    ],
    tones: [Tone(1560, freqEnd: 620, durMs: 320, type: 'sine', gain: 0.22)],
    gain: 0.55,
    cooldownMs: 250,
    maxConcurrent: 1,
  ),
  // Splash: soft lowpassed noise wash + two droplet blips, synced to
  // the ripple rings expanding on a miss reveal.
  AudioEvent.shotSplash: SoundRecipe(
    noises: [
      NoiseBurst(
          durMs: 380,
          filterFreq: 1400,
          filterFreqEnd: 500,
          filterType: 'lowpass',
          gain: 0.8),
    ],
    tones: [
      Tone(880, freqEnd: 520, startMs: 60, durMs: 110, gain: 0.28),
      Tone(1174, freqEnd: 700, startMs: 170, durMs: 120, gain: 0.22),
    ],
    gain: 0.55,
    cooldownMs: 250,
    maxConcurrent: 1,
  ),
  // Hit boom: deep sine thump under a noise crack, synced to the
  // explosion pop on a hit reveal.
  AudioEvent.shotHit: SoundRecipe(
    tones: [
      Tone(140, freqEnd: 55, durMs: 420, gain: 0.9),
      Tone(320, freqEnd: 140, durMs: 180, type: 'triangle', gain: 0.45),
    ],
    noises: [
      NoiseBurst(
          durMs: 300,
          filterFreq: 900,
          filterFreqEnd: 220,
          filterType: 'lowpass',
          gain: 0.9),
    ],
    gain: 0.7,
    cooldownMs: 300,
    maxConcurrent: 1,
  ),
  // Sunk: bigger boom rolling into a two-tone ship horn / alarm,
  // synced to the sunk outline reveal + shockwave.
  AudioEvent.shipSunk: SoundRecipe(
    tones: [
      Tone(120, freqEnd: 48, durMs: 520, gain: 0.95),
      Tone(392, startMs: 260, durMs: 240, type: 'sawtooth', gain: 0.20),
      Tone(311, startMs: 260, durMs: 240, type: 'sawtooth', gain: 0.20),
      Tone(392, startMs: 540, durMs: 420, type: 'sawtooth', gain: 0.22),
      Tone(311, startMs: 540, durMs: 420, type: 'sawtooth', gain: 0.22),
    ],
    noises: [
      NoiseBurst(
          durMs: 420,
          filterFreq: 800,
          filterFreqEnd: 180,
          filterType: 'lowpass',
          gain: 0.9),
      NoiseBurst(
          startMs: 300,
          durMs: 500,
          filterFreq: 600,
          filterFreqEnd: 300,
          filterType: 'lowpass',
          gain: 0.4),
    ],
    gain: 0.7,
    cooldownMs: 600,
    maxConcurrent: 1,
  ),
  AudioEvent.markPlace: SoundRecipe(
    tones: [Tone(540, freqEnd: 720, durMs: 80, type: 'triangle', gain: 0.4)],
    gain: 0.45,
    cooldownMs: 120,
  ),
  AudioEvent.submitPop: SoundRecipe(
    tones: [Tone(500, freqEnd: 900, durMs: 110, type: 'triangle', gain: 0.45)],
    gain: 0.5,
    cooldownMs: 200,
  ),
  AudioEvent.votePop: SoundRecipe(
    tones: [
      Tone(700, durMs: 80, type: 'triangle', gain: 0.4),
      Tone(1050, startMs: 70, durMs: 120, type: 'triangle', gain: 0.4),
    ],
    gain: 0.5,
    cooldownMs: 200,
  ),
  AudioEvent.phaseChange: SoundRecipe(
    tones: [
      Tone(659, durMs: 110, type: 'triangle', gain: 0.35),
      Tone(880, startMs: 100, durMs: 150, type: 'triangle', gain: 0.35),
    ],
    gain: 0.45,
    cooldownMs: 500,
    maxConcurrent: 1,
  ),
  AudioEvent.yourTurn: SoundRecipe(
    tones: [
      Tone(880, durMs: 110, type: 'sine', gain: 0.4),
      Tone(1174, startMs: 105, durMs: 170, type: 'sine', gain: 0.4),
    ],
    gain: 0.5,
    cooldownMs: 700,
    maxConcurrent: 1,
  ),
  AudioEvent.win: SoundRecipe(
    tones: [
      Tone(523, durMs: 150, type: 'triangle', gain: 0.5),
      Tone(659, startMs: 130, durMs: 150, type: 'triangle', gain: 0.5),
      Tone(784, startMs: 260, durMs: 170, type: 'triangle', gain: 0.5),
      Tone(1046, startMs: 390, durMs: 340, type: 'triangle', gain: 0.55),
    ],
    gain: 0.65,
    cooldownMs: 1000,
    maxConcurrent: 1,
  ),
  AudioEvent.lose: SoundRecipe(
    tones: [
      Tone(392, durMs: 200, type: 'triangle', gain: 0.45),
      Tone(330, startMs: 190, durMs: 220, type: 'triangle', gain: 0.45),
      Tone(262, startMs: 380, durMs: 360, type: 'triangle', gain: 0.45),
    ],
    gain: 0.55,
    cooldownMs: 1000,
    maxConcurrent: 1,
  ),
  AudioEvent.draw: SoundRecipe(
    tones: [
      Tone(440, durMs: 160, type: 'triangle', gain: 0.4),
      Tone(440, startMs: 200, durMs: 240, type: 'triangle', gain: 0.4),
    ],
    gain: 0.5,
    cooldownMs: 1000,
    maxConcurrent: 1,
  ),
  AudioEvent.join: SoundRecipe(
    tones: [
      Tone(587, durMs: 100, type: 'triangle', gain: 0.4),
      Tone(880, startMs: 90, durMs: 160, type: 'triangle', gain: 0.4),
    ],
    gain: 0.5,
    cooldownMs: 400,
    maxConcurrent: 1,
  ),
  AudioEvent.messagePop: SoundRecipe(
    tones: [Tone(920, freqEnd: 1240, durMs: 70, type: 'sine', gain: 0.3)],
    gain: 0.35,
    cooldownMs: 250,
    maxConcurrent: 1,
  ),
};

class _QueuedSound {
  final AudioEvent event;
  final String? dedupeKey;
  final DateTime queuedAt;
  const _QueuedSound(this.event, this.dedupeKey, this.queuedAt);
}

/// The one app-wide audio entry point. Games/renderers call [play] at
/// animation start; they never touch an engine directly.
class AudioManager {
  AudioManager({AudioEngine? engine, DateTime Function()? clock})
      : _engine = engine ?? createAudioEngine(),
        _clock = clock ?? DateTime.now;

  static final AudioManager instance = AudioManager();

  static const _prefKey = 'boardverse_sound_enabled';
  static const _maxVoices = 8;
  static const _dedupeCap = 128;
  static const _queueMaxAge = Duration(seconds: 8);

  AudioEngine _engine;
  DateTime Function() _clock;

  /// Swap the engine (tests record dispatched recipes instead of
  /// making noise). Production code never calls this.
  @visibleForTesting
  void debugSetEngine(AudioEngine engine) => _engine = engine;

  /// Widget tests run on fake time; cooldowns read the wall clock,
  /// so tests advance this alongside tester.pump.
  @visibleForTesting
  void debugSetClock(DateTime Function() clock) => _clock = clock;

  bool _enabled = true;
  bool get enabled => _enabled;

  final List<String> _dedupeKeys = [];
  final Map<AudioEvent, DateTime> _lastPlayed = {};
  final List<(AudioEvent, DateTime)> _voices = []; // event, endsAt

  // Animation registry: sounds queued via playAfterAnimations wait
  // until every registered animation has settled.
  final Set<String> _animations = {};
  final List<_QueuedSound> _queue = [];
  final List<(void Function(), Timer)> _settleCallbacks = [];

  /// Saved mute choice, read before runApp (with theme/session).
  /// Default ON; the browser still needs a first gesture to unlock.
  Future<void> loadSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _enabled = prefs.getBool(_prefKey) ?? true;
    } catch (_) {
      _enabled = true;
    }
  }

  void setEnabled(bool enabled) {
    _enabled = enabled;
    if (!enabled) _queue.clear();
    SharedPreferences.getInstance()
        .then((prefs) => prefs.setBool(_prefKey, enabled))
        .catchError((_) => false);
    if (enabled) unlock();
  }

  /// Resume/create the audio context. Safe to call on every gesture.
  void unlock() {
    if (!_enabled) return;
    try {
      _engine.unlock();
    } catch (_) {}
  }

  /// Play [event] now — call this in the same frame its animation
  /// starts. [dedupeKey] (e.g. 'uno:ROOMCODE:42:play') suppresses the
  /// server-confirm replay of an optimistic sound. Returns whether
  /// the sound was actually dispatched.
  bool play(AudioEvent event, {String? dedupeKey}) {
    if (!_enabled) return false;
    try {
      final now = _clock();
      if (dedupeKey != null) {
        if (_dedupeKeys.contains(dedupeKey)) return false;
        _dedupeKeys.add(dedupeKey);
        if (_dedupeKeys.length > _dedupeCap) {
          _dedupeKeys.removeRange(0, _dedupeKeys.length - _dedupeCap);
        }
      }
      final recipe = soundRecipes[event]!;
      final last = _lastPlayed[event];
      if (last != null &&
          now.difference(last).inMilliseconds < recipe.cooldownMs) {
        return false;
      }
      _voices.removeWhere((v) => !v.$2.isAfter(now));
      if (_voices.length >= _maxVoices) return false;
      if (_voices.where((v) => v.$1 == event).length >= recipe.maxConcurrent) {
        return false;
      }
      _lastPlayed[event] = now;
      _voices.add((event, now.add(Duration(milliseconds: recipe.durationMs))));
      _engine.play(recipe);
      return true;
    } catch (_) {
      return false; // audio never breaks gameplay
    }
  }

  /// Register a running animation (flight sequence, dice tumble,
  /// slide). Idempotent per [id] so restarts don't double-count.
  void beginAnimation(String id) => _animations.add(id);

  /// Animation settled. When the last one ends, queued sounds play —
  /// in order, still deduped, dropped if they waited too long (a
  /// stuck animation must not produce a late, out-of-sync ding).
  void endAnimation(String id) {
    _animations.remove(id);
    if (_animations.isNotEmpty) return;
    final queued = List<_QueuedSound>.of(_queue);
    _queue.clear();
    final now = _clock();
    for (final q in queued) {
      if (now.difference(q.queuedAt) > _queueMaxAge) continue;
      play(q.event, dedupeKey: q.dedupeKey);
    }
    final callbacks = List<(void Function(), Timer)>.of(_settleCallbacks);
    _settleCallbacks.clear();
    for (final (callback, timer) in callbacks) {
      timer.cancel();
      callback();
    }
  }

  /// Run [callback] once no registered animation is running
  /// (immediately if none is) — e.g. the game-end overlay appears
  /// after the final flight/slide settles, never mid-animation.
  /// A stuck animation can't block it forever: forced after 4s.
  void runAfterAnimations(void Function() callback) {
    if (_animations.isEmpty) {
      callback();
      return;
    }
    late final (void Function(), Timer) entry;
    entry = (
      callback,
      Timer(const Duration(seconds: 4), () {
        if (_settleCallbacks.remove(entry)) callback();
      })
    );
    _settleCallbacks.add(entry);
  }

  /// Play once no registered animation is running (immediately if
  /// none is). For your-turn/win/lose: the ding lands with the
  /// settled board, not mid-flight.
  void playAfterAnimations(AudioEvent event, {String? dedupeKey}) {
    if (!_enabled) return;
    if (_animations.isEmpty) {
      play(event, dedupeKey: dedupeKey);
    } else {
      _queue.add(_QueuedSound(event, dedupeKey, _clock()));
    }
  }

  /// Leaving a room / logout: forget animations and queued sounds so
  /// nothing fires late in the next screen.
  void resetAnimations() {
    _animations.clear();
    _queue.clear();
    for (final (_, timer) in _settleCallbacks) {
      timer.cancel();
    }
    _settleCallbacks.clear();
  }

  @visibleForTesting
  void debugResetState() {
    _dedupeKeys.clear();
    _lastPlayed.clear();
    _voices.clear();
    resetAnimations();
  }

  // Test visibility.
  bool get hasActiveAnimations => _animations.isNotEmpty;
  int get queuedCount => _queue.length;
}
