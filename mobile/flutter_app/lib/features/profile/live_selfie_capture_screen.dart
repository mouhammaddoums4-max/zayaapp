import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_commons/google_mlkit_commons.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n/l10n.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';

enum _PresenceChallenge { blink, turnHead }

/// In-app camera capture with an on-device face-presence challenge.
/// Camera frames and face measurements stay in memory on the device; only a confirmed still is returned.
class LiveSelfieCaptureScreen extends StatefulWidget {
  const LiveSelfieCaptureScreen({super.key});

  @override
  State<LiveSelfieCaptureScreen> createState() => _LiveSelfieCaptureScreenState();
}

class _LiveSelfieCaptureScreenState extends State<LiveSelfieCaptureScreen> with WidgetsBindingObserver {
  static const _orientations = <DeviceOrientation, int>{
    DeviceOrientation.portraitUp: 0,
    DeviceOrientation.landscapeLeft: 90,
    DeviceOrientation.portraitDown: 180,
    DeviceOrientation.landscapeRight: 270,
  };

  final FaceDetector _faceDetector = FaceDetector(
    options: FaceDetectorOptions(
      enableClassification: true,
      enableTracking: false,
      minFaceSize: 0.12,
      performanceMode: FaceDetectorMode.fast,
    ),
  );
  final _challenge = math.Random.secure().nextBool() ? _PresenceChallenge.blink : _PresenceChallenge.turnHead;

  CameraController? _controller;
  CameraDescription? _camera;
  Uint8List? _capturedBytes;
  String? _cameraError;
  String? _frameError;
  bool _cameraLoading = true;
  bool _processingFrame = false;
  bool _faceCentered = false;
  bool _eyesWereClosed = false;
  bool _headWasTurned = false;
  bool _presenceConfirmed = false;
  bool _takingPicture = false;
  bool? _candidateCentered;
  String? _candidateFrameError;
  int _candidateFrameStreak = 0;
  DateTime _lastUiRefresh = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_startCamera());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_stopCamera());
    unawaited(_faceDetector.close());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      unawaited(_stopCamera());
    } else if (state == AppLifecycleState.resumed && _capturedBytes == null) {
      unawaited(_startCamera());
    }
  }

  Future<void> _startCamera() async {
    if (_capturedBytes != null) return;
    if (mounted) {
      setState(() {
        _cameraLoading = true;
        _cameraError = null;
      });
    }
    await _stopCamera();
    try {
      final cameras = await availableCameras();
      final frontCameras = cameras.where((camera) => camera.lensDirection == CameraLensDirection.front);
      if (frontCameras.isEmpty) throw CameraException('NoFrontCamera', 'No front-facing camera is available.');
      final front = frontCameras.first;

      final controller = CameraController(
        front,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: Platform.isAndroid ? ImageFormatGroup.nv21 : ImageFormatGroup.bgra8888,
      );
      _camera = front;
      _controller = controller;
      await controller.initialize();
      await controller.lockCaptureOrientation(DeviceOrientation.portraitUp);
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() => _cameraLoading = false);
      await controller.startImageStream(_processCameraImage);
    } on CameraException catch (error) {
      if (!mounted) return;
      setState(() {
        _cameraLoading = false;
        _cameraError = error.code.toLowerCase().contains('denied')
            ? context.s.verificationCameraPermission
            : context.s.verificationCameraUnavailable;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _cameraLoading = false;
        _cameraError = context.s.verificationCameraUnavailable;
      });
    }
  }

  Future<void> _stopCamera() async {
    final controller = _controller;
    _controller = null;
    if (controller == null) return;
    try {
      if (controller.value.isStreamingImages) await controller.stopImageStream();
    } catch (_) {
      // The camera can already be closing after Android interrupts the activity.
    }
    try {
      await controller.dispose();
    } catch (_) {
      // Releasing an interrupted camera is best-effort; opening a new instance will retry.
    }
  }

  void _processCameraImage(CameraImage image) {
    if (_processingFrame || _presenceConfirmed || _capturedBytes != null) return;
    final inputImage = _inputImageFromCameraImage(image);
    if (inputImage == null) {
      _setFrameError('unsupported');
      return;
    }
    _processingFrame = true;
    unawaited(_checkPresence(image, inputImage).whenComplete(() => _processingFrame = false));
  }

  Future<void> _checkPresence(CameraImage cameraImage, InputImage inputImage) async {
    try {
      final faces = await _faceDetector.processImage(inputImage);
      if (!mounted || _presenceConfirmed) return;
      if (faces.isEmpty) {
        _updateFeedback(centered: false, frameError: 'none');
        return;
      }
      if (faces.length != 1) {
        _updateFeedback(centered: false, frameError: 'multiple');
        return;
      }

      final face = faces.single;
      final box = face.boundingBox;
      final frameWidth = cameraImage.width.toDouble();
      final frameHeight = cameraImage.height.toDouble();
      final relativeCenterX = box.center.dx / frameWidth;
      final relativeSize = box.shortestSide / math.min(frameWidth, frameHeight);
      final centered =
          relativeCenterX >= 0.12 && relativeCenterX <= 0.88 && relativeSize >= 0.12 && relativeSize <= 0.92;
      if (!centered) {
        _updateFeedback(centered: false, frameError: 'center');
        return;
      }

      var confirmed = false;
      if (_challenge == _PresenceChallenge.blink) {
        final leftEye = face.leftEyeOpenProbability;
        final rightEye = face.rightEyeOpenProbability;
        if (leftEye != null && rightEye != null) {
          if (leftEye < 0.28 && rightEye < 0.28) _eyesWereClosed = true;
          confirmed = _eyesWereClosed && leftEye > 0.68 && rightEye > 0.68;
        }
      } else {
        final yaw = face.headEulerAngleY;
        if (yaw != null) {
          if (yaw.abs() >= 14) _headWasTurned = true;
          confirmed = _headWasTurned && yaw.abs() <= 8;
        }
      }
      _updateFeedback(centered: true, frameError: null, confirmed: confirmed);
    } catch (_) {
      _setFrameError('detector');
    }
  }

  void _updateFeedback({required bool centered, required String? frameError, bool confirmed = false}) {
    if (!mounted) return;
    if (confirmed) {
      if (_presenceConfirmed) return;
      setState(() {
        _faceCentered = true;
        _frameError = null;
        _presenceConfirmed = true;
      });
      return;
    }
    if (_candidateCentered != centered || _candidateFrameError != frameError) {
      _candidateCentered = centered;
      _candidateFrameError = frameError;
      _candidateFrameStreak = 1;
      return;
    }
    _candidateFrameStreak++;
    if (_candidateFrameStreak < 3 || (centered == _faceCentered && frameError == _frameError)) return;
    final now = DateTime.now();
    if (now.difference(_lastUiRefresh).inMilliseconds < 320) return;
    _lastUiRefresh = now;
    setState(() {
      _faceCentered = centered;
      _frameError = frameError;
    });
  }

  void _setFrameError(String error) {
    _updateFeedback(centered: _faceCentered, frameError: error);
  }

  InputImage? _inputImageFromCameraImage(CameraImage image) {
    final controller = _controller;
    final camera = _camera;
    if (controller == null || camera == null) return null;

    final sensorOrientation = camera.sensorOrientation;
    InputImageRotation? rotation;
    if (Platform.isIOS) {
      rotation = InputImageRotationValue.fromRawValue(sensorOrientation);
    } else if (Platform.isAndroid) {
      var compensation = _orientations[controller.value.deviceOrientation];
      if (compensation == null) return null;
      compensation = (sensorOrientation + compensation) % 360;
      rotation = InputImageRotationValue.fromRawValue(compensation);
    }
    if (rotation == null || image.planes.isEmpty) return null;

    final InputImageFormat format;
    final Uint8List bytes;
    if (Platform.isAndroid) {
      format = InputImageFormat.nv21;
      if (image.planes.length == 1) {
        bytes = image.planes.first.bytes;
      } else if (image.planes.length == 3) {
        bytes = _toNv21(image);
      } else {
        return null;
      }
    } else {
      final platformFormat = InputImageFormatValue.fromRawValue(image.format.raw);
      if (platformFormat != InputImageFormat.bgra8888 || image.planes.length != 1) return null;
      format = platformFormat!;
      bytes = image.planes.first.bytes;
    }

    return InputImage.fromBytes(
      bytes: bytes,
      metadata: InputImageMetadata(
        size: Size(image.width.toDouble(), image.height.toDouble()),
        rotation: rotation,
        format: format,
        bytesPerRow: image.planes.first.bytesPerRow,
      ),
    );
  }

  Uint8List _toNv21(CameraImage image) {
    final width = image.width;
    final height = image.height;
    final ySize = width * height;
    final output = Uint8List(ySize + (ySize ~/ 2));
    final yPlane = image.planes[0];
    var destination = 0;
    for (var y = 0; y < height; y++) {
      final rowStart = y * yPlane.bytesPerRow;
      for (var x = 0; x < width; x++) {
        output[destination++] = yPlane.bytes[rowStart + x * (yPlane.bytesPerPixel ?? 1)];
      }
    }

    final uPlane = image.planes[1];
    final vPlane = image.planes[2];
    final chromaPixelStride = uPlane.bytesPerPixel ?? 1;
    final chromaWidth = (width + 1) ~/ 2;
    final chromaHeight = (height + 1) ~/ 2;
    for (var y = 0; y < chromaHeight; y++) {
      final uRow = y * uPlane.bytesPerRow;
      final vRow = y * vPlane.bytesPerRow;
      for (var x = 0; x < chromaWidth; x++) {
        final pixel = x * chromaPixelStride;
        if (destination + 1 >= output.length) break;
        output[destination++] = vPlane.bytes[vRow + pixel];
        output[destination++] = uPlane.bytes[uRow + pixel];
      }
    }
    return output;
  }

  String get _feedbackText {
    if (_cameraError != null) return _cameraError!;
    if (_frameError == 'detector' || _frameError == 'unsupported') return context.s.verificationCameraUnavailable;
    if (_frameError == 'multiple') return context.s.verificationCameraMultipleFaces;
    if (_frameError == 'none') return context.s.verificationCameraNoFace;
    if (!_faceCentered || _frameError == 'center') return context.s.verificationCameraCenterFace;
    if (_presenceConfirmed) return context.s.verificationCameraReady;
    return _challenge == _PresenceChallenge.blink
        ? context.s.verificationCameraBlink
        : context.s.verificationCameraTurnHead;
  }

  Future<void> _capture() async {
    final controller = _controller;
    if (controller == null || !_presenceConfirmed || _takingPicture) return;
    setState(() => _takingPicture = true);
    try {
      if (controller.value.isStreamingImages) await controller.stopImageStream();
      final photo = await controller.takePicture();
      final bytes = await photo.readAsBytes();
      await File(photo.path).delete();
      if (mounted) setState(() => _capturedBytes = bytes);
    } catch (_) {
      if (mounted) {
        showZayaSnack(context, context.s.verificationCameraUnavailable, error: true);
        try {
          await controller.startImageStream(_processCameraImage);
        } catch (_) {}
      }
    } finally {
      if (mounted) setState(() => _takingPicture = false);
    }
  }

  Future<void> _retake() async {
    setState(() {
      _capturedBytes = null;
      _presenceConfirmed = false;
      _faceCentered = false;
      _eyesWereClosed = false;
      _headWasTurned = false;
      _frameError = null;
      _candidateCentered = null;
      _candidateFrameError = null;
      _candidateFrameStreak = 0;
      _cameraLoading = false;
    });
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      await _startCamera();
      return;
    }
    try {
      await controller.startImageStream(_processCameraImage);
    } catch (_) {
      await _startCamera();
    }
  }

  void _usePhoto() {
    final bytes = _capturedBytes;
    if (bytes != null) Navigator.of(context).pop<Uint8List>(bytes);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(s.verificationCameraTitle),
        centerTitle: true,
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(child: _capturedBytes == null ? _cameraView() : _capturedView()),
            _actionPanel(),
          ],
        ),
      ),
    );
  }

  Widget _cameraView() {
    final controller = _controller;
    if (_cameraLoading) return const Center(child: CircularProgressIndicator(color: Colors.white));
    if (_cameraError != null || controller == null || !controller.value.isInitialized) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.no_photography_outlined, size: 54, color: Colors.white70),
              const SizedBox(height: 16),
              Text(
                _cameraError ?? context.s.verificationCameraUnavailable,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white),
              ),
              const SizedBox(height: 12),
              OutlinedButton(onPressed: _startCamera, child: Text(context.s.verificationCameraRetry)),
            ],
          ),
        ),
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        Center(child: CameraPreview(controller)),
        CustomPaint(painter: _FaceGuidePainter(ready: _presenceConfirmed)),
        Align(
          alignment: const Alignment(0, -0.78),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.72),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.white.withValues(alpha: 0.4)),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Text(
                  context.s.verificationCameraIntro,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    height: 1.25,
                    shadows: [Shadow(color: Colors.black, blurRadius: 12, offset: Offset(0, 1))],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _capturedView() => Center(
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: Image.memory(_capturedBytes!, fit: BoxFit.contain, width: double.infinity, height: double.infinity),
      ),
    ),
  );

  Widget _actionPanel() => Container(
    width: double.infinity,
    padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
    decoration: const BoxDecoration(color: Color(0xFF171717)),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_capturedBytes == null) ...[
          Row(
            children: [
              Icon(
                _faceCentered ? Icons.face_retouching_natural : Icons.face_outlined,
                color: _presenceConfirmed ? ZColors.success : Colors.white70,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _cameraLoading ? context.s.verificationCameraAnalyzing : _feedbackText,
                  style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700, height: 1.35),
                ),
              ),
              if (_presenceConfirmed) const Icon(Icons.check_circle, color: ZColors.success),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _presenceConfirmed && !_takingPicture ? _capture : null,
              icon: _takingPicture
                  ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.camera_alt_outlined),
              label: Text(context.s.verificationCameraCapture),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            context.s.verificationCameraLocalProcessing,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white60, fontSize: 12, height: 1.35),
          ),
        ] else ...[
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _retake,
                  icon: const Icon(Icons.refresh),
                  label: Text(context.s.verificationCameraRetake),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    backgroundColor: Colors.white.withValues(alpha: 0.12),
                    side: const BorderSide(color: Colors.white, width: 1.5),
                    textStyle: const TextStyle(fontWeight: FontWeight.w700),
                    minimumSize: const Size.fromHeight(48),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.icon(
                  onPressed: _usePhoto,
                  icon: const Icon(Icons.check),
                  label: Text(context.s.verificationCameraUsePhoto),
                  style: FilledButton.styleFrom(
                    backgroundColor: ZColors.brand,
                    foregroundColor: Colors.white,
                    textStyle: const TextStyle(fontWeight: FontWeight.w700),
                    minimumSize: const Size.fromHeight(48),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            context.s.verificationCameraLocalProcessing,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white60, fontSize: 12, height: 1.35),
          ),
        ],
      ],
    ),
  );
}

class _FaceGuidePainter extends CustomPainter {
  const _FaceGuidePainter({required this.ready});
  final bool ready;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = math.min(size.width * 0.40, size.height * 0.34);
    final center = Offset(size.width / 2, size.height / 2);
    final circle = Path()..addOval(Rect.fromCircle(center: center, radius: radius));
    final outside = Path.combine(PathOperation.difference, Path()..addRect(Offset.zero & size), circle);
    canvas.drawPath(outside, Paint()..color = Colors.black.withValues(alpha: 0.42));
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = ready ? ZColors.success : Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4,
    );
    if (ready) {
      canvas.drawCircle(
        center,
        radius - 8,
        Paint()
          ..color = ZColors.success.withValues(alpha: 0.45)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _FaceGuidePainter oldDelegate) => ready != oldDelegate.ready;
}
