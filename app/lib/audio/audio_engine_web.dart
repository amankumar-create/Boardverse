import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:math' as math;

import 'audio_manager.dart';

/// Web Audio synthesis engine: oscillators + filtered noise, no asset
/// files. One shared AudioContext, created/resumed on user gesture
/// (browser autoplay policy; on iOS the hardware silent switch also
/// mutes Web Audio — that's the user's choice, we don't fight it).
/// Master gain is deliberately subtle.
class _WebAudioEngine implements AudioEngine {
  _AudioContext? _ctx;
  _GainNode? _master;
  _AudioBuffer? _noiseBuffer;
  final _rng = math.Random();

  _AudioContext? _ensure() {
    if (_ctx != null) return _ctx;
    try {
      final ctor = _audioContextCtor();
      if (ctor == null) return null;
      final ctx = ctor.callAsConstructor<_AudioContext>();
      final master = ctx.createGain();
      master.gain.value = 0.5;
      master.connect(ctx.destination);
      _ctx = ctx;
      _master = master;
    } catch (_) {
      _ctx = null;
      _master = null;
    }
    return _ctx;
  }

  @override
  void unlock() {
    final ctx = _ensure();
    if (ctx == null) return;
    try {
      if (ctx.state == 'suspended') ctx.resume();
    } catch (_) {}
  }

  @override
  void play(SoundRecipe recipe) {
    final ctx = _ensure();
    final master = _master;
    if (ctx == null || master == null) return;
    try {
      // If still suspended (no gesture yet), scheduling at
      // currentTime and resuming plays as soon as it unlocks; sounds
      // are short so a stale one is harmless. Prefer unlock() on
      // pointer-down so this is already running.
      if (ctx.state == 'suspended') ctx.resume();
      final t0 = ctx.currentTime + 0.01;
      for (final tone in recipe.tones) {
        _tone(ctx, master, tone, t0, recipe.gain);
      }
      for (final noise in recipe.noises) {
        _noise(ctx, master, noise, t0, recipe.gain);
      }
    } catch (_) {}
  }

  void _tone(_AudioContext ctx, _GainNode master, Tone tone, double t0,
      double recipeGain) {
    final start = t0 + tone.startMs / 1000;
    final dur = tone.durMs / 1000;
    final osc = ctx.createOscillator();
    osc.type = tone.type;
    osc.frequency.setValueAtTime(tone.freq, start);
    if (tone.freqEnd != null) {
      osc.frequency.exponentialRampToValueAtTime(
          math.max(1, tone.freqEnd!), start + dur);
    }
    final gain = ctx.createGain();
    final peak = math.max(0.0001, tone.gain * recipeGain);
    gain.gain.setValueAtTime(0.0001, start);
    gain.gain.exponentialRampToValueAtTime(peak, start + 0.012);
    gain.gain.exponentialRampToValueAtTime(0.0001, start + dur);
    osc.connect(gain);
    gain.connect(master);
    osc.start(start);
    osc.stop(start + dur + 0.05);
  }

  void _noise(_AudioContext ctx, _GainNode master, NoiseBurst noise, double t0,
      double recipeGain) {
    final start = t0 + noise.startMs / 1000;
    final dur = noise.durMs / 1000;
    final source = ctx.createBufferSource();
    source.buffer = _noiseBufferFor(ctx);
    final filter = ctx.createBiquadFilter();
    filter.type = noise.filterType;
    filter.frequency.setValueAtTime(noise.filterFreq, start);
    if (noise.filterFreqEnd != null) {
      filter.frequency.exponentialRampToValueAtTime(
          math.max(10, noise.filterFreqEnd!), start + dur);
    }
    filter.Q.value = noise.q;
    final gain = ctx.createGain();
    final peak = math.max(0.0001, noise.gain * recipeGain);
    // Attack/decay envelope so whooshes swell instead of clicking.
    gain.gain.setValueAtTime(0.0001, start);
    gain.gain
        .exponentialRampToValueAtTime(peak, start + math.min(0.05, dur * 0.35));
    gain.gain.exponentialRampToValueAtTime(0.0001, start + dur);
    source.connect(filter);
    filter.connect(gain);
    gain.connect(master);
    // Random offset into the shared noise buffer so repeats vary.
    source.start(start, _rng.nextDouble() * 0.5);
    source.stop(start + dur + 0.05);
  }

  _AudioBuffer _noiseBufferFor(_AudioContext ctx) {
    final existing = _noiseBuffer;
    if (existing != null) return existing;
    final length = ctx.sampleRate.round(); // 1s of white noise, reused
    final buffer = ctx.createBuffer(1, length, ctx.sampleRate);
    final data = buffer.getChannelData(0).toDart;
    for (var i = 0; i < data.length; i++) {
      data[i] = _rng.nextDouble() * 2 - 1;
    }
    _noiseBuffer = buffer;
    return buffer;
  }
}

AudioEngine createAudioEngine() => _WebAudioEngine();

// --- Minimal Web Audio interop (no package:web dependency) ---

JSFunction? _audioContextCtor() {
  final g = globalContext;
  if (g.has('AudioContext')) {
    return g.getProperty<JSFunction>('AudioContext'.toJS);
  }
  if (g.has('webkitAudioContext')) {
    return g.getProperty<JSFunction>('webkitAudioContext'.toJS);
  }
  return null;
}

extension type _AudioContext._(JSObject _) implements JSObject {
  external double get currentTime;
  external double get sampleRate;
  external String get state;
  external _AudioNode get destination;
  external JSPromise<JSAny?> resume();
  external _OscillatorNode createOscillator();
  external _GainNode createGain();
  external _BiquadFilterNode createBiquadFilter();
  external _BufferSourceNode createBufferSource();
  external _AudioBuffer createBuffer(
      int channels, int length, double sampleRate);
}

extension type _AudioNode._(JSObject _) implements JSObject {
  external void connect(_AudioNode destination);
}

extension type _AudioParam._(JSObject _) implements JSObject {
  external double get value;
  external set value(double v);
  external void setValueAtTime(double value, double startTime);
  external void exponentialRampToValueAtTime(double value, double endTime);
}

extension type _GainNode._(JSObject _) implements _AudioNode {
  external _AudioParam get gain;
}

extension type _OscillatorNode._(JSObject _) implements _AudioNode {
  external set type(String value);
  external _AudioParam get frequency;
  external void start(double when);
  external void stop(double when);
}

extension type _BiquadFilterNode._(JSObject _) implements _AudioNode {
  external set type(String value);
  external _AudioParam get frequency;
  external _AudioParam get Q;
}

extension type _BufferSourceNode._(JSObject _) implements _AudioNode {
  external set buffer(_AudioBuffer value);
  external void start(double when, double offset);
  external void stop(double when);
}

extension type _AudioBuffer._(JSObject _) implements JSObject {
  external JSFloat32Array getChannelData(int channel);
}
