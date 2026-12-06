import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

enum SkillVideoSourceType { asset, network }

@immutable
class SkillVideoSource {
  const SkillVideoSource._({
    required this.type,
    required this.path,
    this.uri,
  });

  const SkillVideoSource.asset(String assetPath)
      : this._(
          type: SkillVideoSourceType.asset,
          path: assetPath,
        );

  SkillVideoSource.network(Uri networkUri)
      : this._(
          type: SkillVideoSourceType.network,
          path: networkUri.toString(),
          uri: networkUri,
        );

  final SkillVideoSourceType type;
  final String path;
  final Uri? uri;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is SkillVideoSource &&
            other.type == type &&
            other.path == path &&
            other.uri == uri);
  }

  @override
  int get hashCode => Object.hash(type, path, uri);
}

/// Resolves a Firestore step `videoUrl` into either a bundled asset source
/// (`asset:...`) or a network URI source. Returns `null` when empty or invalid.
SkillVideoSource? resolveSkillVideoSource(String rawUrl) {
  final trimmed = rawUrl.trim();
  if (trimmed.isEmpty) {
    return null;
  }

  if (trimmed.startsWith('asset:')) {
    final assetPath = trimmed.substring('asset:'.length).trim();
    if (assetPath.isEmpty) {
      return null;
    }
    return SkillVideoSource.asset(assetPath);
  }

  final uri = Uri.tryParse(trimmed);
  if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
    return null;
  }
  return SkillVideoSource.network(uri);
}

/// Thin abstraction over `VideoPlayerController` so the player UI can be tested
/// deterministically without platform video codecs.
abstract class SkillVideoController extends ChangeNotifier {
  bool get isInitialized;
  bool get isPlaying;
  bool get hasError;
  bool get isCompleted;
  double get aspectRatio;
  double get playbackSpeed;
  Duration get position;
  Duration get duration;

  Future<void> initialize();
  Future<void> play();
  Future<void> pause();
  Future<void> seekTo(Duration position);
  Future<void> setPlaybackSpeed(double speed);
  Widget buildView(BuildContext context);
  Future<void> disposeController();
}

class PlatformSkillVideoController extends SkillVideoController {
  PlatformSkillVideoController._(this._controller) {
    _controller.addListener(_onValueChanged);
  }

  factory PlatformSkillVideoController.fromSource(SkillVideoSource source) {
    final VideoPlayerController controller = switch (source.type) {
      SkillVideoSourceType.asset => VideoPlayerController.asset(source.path),
      SkillVideoSourceType.network =>
        VideoPlayerController.networkUrl(source.uri!),
    };
    return PlatformSkillVideoController._(controller);
  }

  final VideoPlayerController _controller;
  bool _isDisposed = false;

  void _onValueChanged() {
    if (!_isDisposed) {
      notifyListeners();
    }
  }

  @override
  bool get isInitialized => _controller.value.isInitialized;

  @override
  bool get isPlaying => _controller.value.isPlaying;

  @override
  bool get hasError => _controller.value.hasError;

  @override
  bool get isCompleted {
    final value = _controller.value;
    if (!value.isInitialized) return false;
    if (value.isCompleted) return true;
    return value.duration > Duration.zero &&
        value.position >= value.duration &&
        !value.isPlaying;
  }

  @override
  double get aspectRatio {
    final ratio = _controller.value.aspectRatio;
    if (ratio.isFinite && ratio > 0) {
      return ratio;
    }
    return 16 / 9;
  }

  @override
  double get playbackSpeed => _controller.value.playbackSpeed;

  @override
  Duration get position => _controller.value.position;

  @override
  Duration get duration => _controller.value.duration;

  @override
  Future<void> initialize() => _controller.initialize();

  @override
  Future<void> play() => _controller.play();

  @override
  Future<void> pause() => _controller.pause();

  @override
  Future<void> seekTo(Duration position) => _controller.seekTo(position);

  @override
  Future<void> setPlaybackSpeed(double speed) =>
      _controller.setPlaybackSpeed(speed);

  @override
  Widget buildView(BuildContext context) => VideoPlayer(_controller);

  @override
  Future<void> disposeController() async {
    if (_isDisposed) return;
    _isDisposed = true;
    _controller.removeListener(_onValueChanged);
    await _controller.dispose();
    super.dispose();
  }
}

/// Thin wrapper around `WakelockPlus` to keep the screen awake during playback.
abstract class ScreenWakeLock {
  Future<void> enable();
  Future<void> disable();
}

class PlatformScreenWakeLock implements ScreenWakeLock {
  @override
  Future<void> enable() async {
    try {
      await WakelockPlus.enable();
    } catch (_) {
      // Ignore on unsupported platforms or test bindings.
    }
  }

  @override
  Future<void> disable() async {
    try {
      await WakelockPlus.disable();
    } catch (_) {
      // Ignore on unsupported platforms or test bindings.
    }
  }
}

typedef SkillVideoControllerFactory = SkillVideoController Function(
  SkillVideoSource source,
);

final skillVideoControllerFactoryProvider =
    Provider<SkillVideoControllerFactory>((ref) {
  return PlatformSkillVideoController.fromSource;
});

final screenWakeLockProvider = Provider<ScreenWakeLock>((ref) {
  return PlatformScreenWakeLock();
});
