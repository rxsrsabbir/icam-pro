import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:google_mlkit_selfie_segmentation/google_mlkit_selfie_segmentation.dart';
import 'package:path_provider/path_provider.dart';

List<CameraDescription> cameras = [];

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  cameras = await availableCameras();
  runApp(const MaterialApp(
    debugShowCheckedModeBanner: false,
    home: IOS26LiquidGlassCamera(),
  ));
}

// iOS 26 আসল Liquid Glass বাবল/পিল উইজেট
class IOS26LiquidGlass extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final bool isSelected;
  final Color? customTint;

  const IOS26LiquidGlass({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    this.borderRadius = 32,
    this.isSelected = false,
    this.customTint,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 25.0, sigmaY: 25.0),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          padding: padding,
          decoration: BoxDecoration(
            color: customTint ??
                (isSelected
                    ? Colors.amber.withOpacity(0.28)
                    : const Color(0x481C1C1E)),
            borderRadius: BorderRadius.circular(borderRadius),
            border: Border.all(
              color: isSelected
                  ? Colors.amber.withOpacity(0.85)
                  : Colors.white.withOpacity(0.32),
              width: 1.1,
            ),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Colors.white.withOpacity(0.28),
                Colors.white.withOpacity(0.05),
                Colors.white.withOpacity(0.16),
              ],
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.35),
                blurRadius: 14,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: child,
        ),
      ),
    );
  }
}

class IOS26LiquidGlassCamera extends StatefulWidget {
  const IOS26LiquidGlassCamera({super.key});

  @override
  State<IOS26LiquidGlassCamera> createState() => _IOS26LiquidGlassCameraState();
}

class _IOS26LiquidGlassCameraState extends State<IOS26LiquidGlassCamera>
    with SingleTickerProviderStateMixin {
  CameraController? controller;
  int selectedCameraIdx = 0;

  // iOS 26 সব ক্যামেরা মোড
  final List<String> modes = [
    'TIME-LAPSE',
    'SLO-MO',
    'CINEMATIC',
    'VIDEO',
    'PHOTO',
    'PORTRAIT',
    'PANO'
  ];
  String currentMode = 'PHOTO';

  // জুম ও অপটিক্যাল লেন্স কন্ট্রোল
  double currentZoom = 1.0;
  double hardwareMinZoom = 1.0;
  double hardwareMaxZoom = 10.0;
  bool isWideMode = false;
  bool hasUltraWideLens = false;
  bool showZoomDial = false;

  late AnimationController _zoomAnimController;
  Animation<double>? _zoomAnimation;
  bool _isSettingZoom = false;
  double _baseScaleZoom = 1.0;

  // iOS 26 Pop-over Glass Menu (Flash, Live, Timer, Exposure, Ratio, Styles, Grid)
  bool showGlassMenu = false;
  int flashState = 0; // 0=Off, 1=Auto, 2=On
  bool livePhotoOn = true;
  int timerSeconds = 0; // 0, 3, 10
  int countdown = 0;
  String aspectRatio = '4:3'; // '4:3', '16:9', '1:1'
  bool showGrid = true;
  bool showStylesBar = false;

  // এক্সপোজার ও ফোকাস
  double currentExposure = 0.0;
  double minExposure = -2.0;
  double maxExposure = 2.0;
  Offset? focusPoint;
  bool showFocusBox = false;

  // AI পোর্ট্রেট ও f-stop অ্যাপারচার
  final SelfieSegmenter _segmenter = SelfieSegmenter(
    mode: SegmenterMode.single,
    enableRawSizeMask: true,
  );
  bool _isBusy = false;
  final List<double> fStops = [1.4, 2.0, 2.8, 4.0, 5.6, 8.0, 11.0, 16.0];
  int selectedFStopIndex = 0;
  bool showApertureBar = false;

  // ভিডিও, QuickTake ও FPS
  bool isRecording = false;
  bool isQuickTake = false;
  int selectedFps = 60;
  int recordSeconds = 0;
  Timer? _recordTimer;
  double dragStartY = 0.0;
  double zoomAtDragStart = 1.0;

  String? lastMediaPath;
  final GlobalKey _previewKey = GlobalKey();

  // iPhone Photographic Styles & Filters
  int selectedFilterIndex = 1;
  final List<Map<String, dynamic>> iPhoneStyles = [
    {
      'name': 'Standard',
      'matrix': <double>[
        1, 0, 0, 0, 0,
        0, 1, 0, 0, 0,
        0, 0, 1, 0, 0,
        0, 0, 0, 1, 0,
      ]
    },
    {
      'name': 'Vivid',
      'matrix': <double>[
        1.18, -0.04, -0.02, 0, 6,
        -0.03, 1.14, -0.03, 0, 5,
        -0.02, -0.04, 1.20, 0, 8,
        0, 0, 0, 1, 0,
      ]
    },
    {
      'name': 'Rich Contrast',
      'matrix': <double>[
        1.22, -0.05, -0.04, 0, -4,
        -0.04, 1.18, -0.04, 0, -4,
        -0.04, -0.05, 1.22, 0, -2,
        0, 0, 0, 1, 0,
      ]
    },
    {
      'name': 'Warm',
      'matrix': <double>[
        1.20, 0.03, -0.04, 0, 12,
        -0.01, 1.12, -0.02, 0, 6,
        -0.04, -0.04, 1.02, 0, 0,
        0, 0, 0, 1, 0,
      ]
    },
    {
      'name': 'Cool',
      'matrix': <double>[
        1.04, -0.03, 0.02, 0, 0,
        -0.02, 1.12, 0.02, 0, 6,
        0.02, 0.04, 1.22, 0, 12,
        0, 0, 0, 1, 0,
      ]
    },
    {
      'name': 'Dramatic',
      'matrix': <double>[
        1.26, -0.08, -0.08, 0, -10,
        -0.08, 1.26, -0.08, 0, -10,
        -0.08, -0.08, 1.26, 0, -10,
        0, 0, 0, 1, 0,
      ]
    },
    {
      'name': 'Noir',
      'matrix': <double>[
        0.33, 0.59, 0.11, 0, -8,
        0.33, 0.59, 0.11, 0, -8,
        0.33, 0.59, 0.11, 0, -8,
        0, 0, 0, 1, 0,
      ]
    },
  ];

@override
  void initState() {
    super.initState();
    _zoomAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
    )..addListener(() {
        if (_zoomAnimation != null) {
          _applyZoom(_zoomAnimation!.value);
        }
      });

    if (cameras.isNotEmpty) {
      initCamera(cameras[selectedCameraIdx]);
    }
  }

  Future<void> initCamera(CameraDescription cameraDescription) async {
    await controller?.dispose();
    bool isVideo = (currentMode == 'VIDEO' ||
        currentMode == 'CINEMATIC' ||
        currentMode == 'SLO-MO' ||
        currentMode == 'TIME-LAPSE');

    controller = CameraController(
      cameraDescription,
      ResolutionPreset.high,
      enableAudio: false,
      fps: isVideo ? selectedFps : 30,
      imageFormatGroup: ImageFormatGroup.jpeg,
    );

    try {
      await controller!.initialize();
      hardwareMinZoom = await controller!.getMinZoomLevel();
      double rawMax = await controller!.getMaxZoomLevel();
      hardwareMaxZoom = rawMax > 10.0 ? 10.0 : rawMax;
      hasUltraWideLens = hardwareMinZoom < 0.9;

      minExposure = await controller!.getMinExposureOffset();
      maxExposure = await controller!.getMaxExposureOffset();
      currentExposure = 0.0;

      if (currentMode == 'CINEMATIC' || currentMode == 'PORTRAIT') {
        currentZoom = 2.0.clamp(1.0, hardwareMaxZoom);
      } else {
        currentZoom = 1.0.clamp(hardwareMinZoom, hardwareMaxZoom);
      }
      await controller!.setZoomLevel(currentZoom);

      if (mounted) setState(() {});
    } catch (e) {
      debugPrint("Camera Error: $e");
    }
  }

  Future<void> _applyZoom(double val) async {
    if (controller == null || !controller!.value.isInitialized) return;
    setState(() => currentZoom = val);
    if (_isSettingZoom) return;
    _isSettingZoom = true;
    try {
      await controller!.setZoomLevel(val);
    } catch (_) {
    } finally {
      _isSettingZoom = false;
    }
  }

  void smoothZoomTo(double target, {bool wide = false}) {
    HapticFeedback.selectionClick();
    if (controller == null || !controller!.value.isInitialized) return;
    bool isDepth = (currentMode == 'CINEMATIC' || currentMode == 'PORTRAIT');

    double finalTarget;
    if (isDepth) {
      isWideMode = false;
      finalTarget = target.clamp(1.0, 2.5.clamp(1.0, hardwareMaxZoom));
    } else {
      isWideMode = wide;
      finalTarget = wide
          ? (hasUltraWideLens ? hardwareMinZoom : 1.0)
          : target.clamp(1.0, hardwareMaxZoom);
    }

    _zoomAnimation = Tween<double>(begin: currentZoom, end: finalTarget).animate(
      CurvedAnimation(parent: _zoomAnimController, curve: Curves.easeOutCubic),
    );
    _zoomAnimController.forward(from: 0.0);
  }

  void directZoom(double target) {
    if (controller == null || !controller!.value.isInitialized) return;
    _zoomAnimController.stop();
    bool isDepth = (currentMode == 'CINEMATIC' || currentMode == 'PORTRAIT');
    double maxAllowed =
        isDepth ? 2.5.clamp(1.0, hardwareMaxZoom) : hardwareMaxZoom;
    setState(() => isWideMode = false);
    _applyZoom(target.clamp(1.0, maxAllowed));
  }

  void switchMode(String newMode) {
    if (currentMode == newMode || isRecording) return;
    HapticFeedback.lightImpact();
    setState(() {
      currentMode = newMode;
      isWideMode = false;
      showGlassMenu = false;
      showApertureBar = (newMode == 'PORTRAIT' || newMode == 'CINEMATIC');
    });
    initCamera(cameras[selectedCameraIdx]);
  }

  Future<void> onTapFocus(
      TapDownDetails details, BoxConstraints constraints) async {
    if (controller == null || !controller!.value.isInitialized) return;
    HapticFeedback.selectionClick();
    final offset = Offset(
      (details.localPosition.dx / constraints.maxWidth).clamp(0.0, 1.0),
      (details.localPosition.dy / constraints.maxHeight).clamp(0.0, 1.0),
    );
    setState(() {
      focusPoint = offset;
      showFocusBox = true;
      showGlassMenu = false;
    });
    try {
      await controller!.setFocusPoint(offset);
      await controller!.setExposurePoint(offset);
    } catch (_) {}

    Future.delayed(const Duration(seconds: 3), () {
      if (mounted && currentMode != 'PORTRAIT' && currentMode != 'CINEMATIC') {
        setState(() => showFocusBox = false);
      }
    });
  }

  Future<void> _setExposure(double val) async {
    if (controller == null) return;
    setState(() => currentExposure = val);
    try {
      await controller!.setExposureOffset(val);
    } catch (_) {}
  }

  Future<String> _applyPortraitAI(String rawPath, double blurSigma) async {
    final inputImage = InputImage.fromFilePath(rawPath);
    final mask = await _segmenter.processImage(inputImage);

    final bytes = await File(rawPath).readAsBytes();
    final codec = await ui.instantiateImageCodec(bytes, targetWidth: 1440);
    final frame = await codec.getNextFrame();
    final ui.Image originalImg = frame.image;

    final int w = originalImg.width;
    final int h = originalImg.height;

    final recorder = ui.PictureRecorder();
    final canvas =
        Canvas(recorder, Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()));

    final List<double> baseMatrix =
        List<double>.from(iPhoneStyles[selectedFilterIndex]['matrix']);
    final Paint subjectPaint = Paint()
      ..filterQuality = FilterQuality.high
      ..colorFilter = ColorFilter.matrix(baseMatrix);

    if (blurSigma > 0.3) {
      final Paint blurPaint = Paint()
        ..imageFilter = ui.ImageFilter.blur(
            sigmaX: blurSigma * 2.5, sigmaY: blurSigma * 2.5)
        ..colorFilter = ColorFilter.matrix(baseMatrix);
      canvas.drawImage(originalImg, Offset.zero, blurPaint);
    } else {
      canvas.drawImage(originalImg, Offset.zero, subjectPaint);
    }

    if (mask != null && blurSigma > 0.3) {
      final int mw = mask.width;
      final int mh = mask.height;
      final Uint8List rgbaBytes = Uint8List(mw * mh * 4);

      for (int i = 0; i < mw * mh; i++) {
        double conf = mask.confidences[i];
        int alpha = conf >= 0.25
            ? 255
            : (conf > 0.08 ? ((conf / 0.25) * 255).toInt() : 0);
        rgbaBytes[i * 4] = 255;
        rgbaBytes[i * 4 + 1] = 255;
        rgbaBytes[i * 4 + 2] = 255;
        rgbaBytes[i * 4 + 3] = alpha;
      }

      final Completer<ui.Image> completer = Completer();
      ui.decodeImageFromPixels(rgbaBytes, mw, mh, ui.PixelFormat.rgba8888,
          (img) => completer.complete(img));
      final ui.Image maskImg = await completer.future;

      canvas.saveLayer(
          Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), Paint());
      canvas.drawImage(originalImg, Offset.zero, subjectPaint);
      canvas.drawImageRect(
        maskImg,
        Rect.fromLTWH(0, 0, mw.toDouble(), mh.toDouble()),
        Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
        Paint()
          ..filterQuality = FilterQuality.high
          ..blendMode = BlendMode.dstIn,
      );
      canvas.restore();
    }

    final picture = recorder.endRecording();
    final ui.Image finalImg = await picture.toImage(w, h);
    final byteData = await finalImg.toByteData(format: ui.ImageByteFormat.png);

    final dir = await getTemporaryDirectory();
    final outPath =
        '${dir.path}/iCam_Portrait_${DateTime.now().millisecondsSinceEpoch}.png';
    await File(outPath).writeAsBytes(byteData!.buffer.asUint8List());
    return outPath;
  }
  Future<void> triggerShutter() async {
    if (controller == null || !controller!.value.isInitialized || _isBusy) {
      return;
    }

    if (timerSeconds > 0 && countdown == 0) {
      setState(() => countdown = timerSeconds);
      for (int i = timerSeconds; i > 0; i--) {
        if (!mounted) return;
        setState(() => countdown = i);
        HapticFeedback.selectionClick();
        await Future.delayed(const Duration(seconds: 1));
      }
      setState(() => countdown = 0);
    }

    HapticFeedback.mediumImpact();
    setState(() => _isBusy = true);

    try {
      if (flashState == 2) {
        await controller!.setFlashMode(FlashMode.torch);
      } else if (flashState == 1) {
        await controller!.setFlashMode(FlashMode.auto);
      } else {
        await controller!.setFlashMode(FlashMode.off);
      }

      final XFile rawFile = await controller!.takePicture();

      if (flashState == 2) {
        await controller!.setFlashMode(FlashMode.off);
      }

      String savedPath = rawFile.path;

      if (currentMode == 'PORTRAIT') {
        double blurSigma =
            ((fStops.length - 1 - selectedFStopIndex) / (fStops.length - 1)) *
                7.5;
        savedPath = await _applyPortraitAI(rawFile.path, blurSigma);
      } else if (selectedFilterIndex != 0 ||
          isWideMode ||
          aspectRatio != '4:3') {
        RenderRepaintBoundary boundary = _previewKey.currentContext!
            .findRenderObject() as RenderRepaintBoundary;
        ui.Image image = await boundary.toImage(pixelRatio: 2.5);
        final byteData =
            await image.toByteData(format: ui.ImageByteFormat.png);
        final dir = await getTemporaryDirectory();
        savedPath =
            '${dir.path}/iCam_${DateTime.now().millisecondsSinceEpoch}.png';
        await File(savedPath).writeAsBytes(byteData!.buffer.asUint8List());
      }

      await Gal.putImage(savedPath);
      setState(() {
        lastMediaPath = savedPath;
        _isBusy = false;
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(
                  livePhotoOn ? 'LIVE • Saved to Photos' : 'Saved to Photos'),
              duration: const Duration(milliseconds: 650)),
        );
      }
    } catch (e) {
      setState(() => _isBusy = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Capture Error: $e')),
        );
      }
    }
  }

  Future<void> startVideo() async {
    if (controller == null || isRecording) return;
    HapticFeedback.heavyImpact();
    try {
      if (flashState == 2) await controller!.setFlashMode(FlashMode.torch);
      await controller!.startVideoRecording();
      recordSeconds = 0;
      _recordTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() => recordSeconds++);
      });
      setState(() => isRecording = true);
    } catch (e) {
      debugPrint("Video Start Error: $e");
    }
  }

  Future<void> stopVideo() async {
    if (controller == null || !isRecording) return;
    HapticFeedback.mediumImpact();
    _recordTimer?.cancel();
    try {
      final XFile videoFile = await controller!.stopVideoRecording();
      await controller!.setFlashMode(FlashMode.off);
      await Gal.putVideo(videoFile.path);
      setState(() {
        isRecording = false;
        isQuickTake = false;
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('Video Saved to Gallery'),
              duration: Duration(milliseconds: 800)),
        );
      }
    } catch (e) {
      setState(() => isRecording = false);
    }
  }

  void flipCamera() {
    if (cameras.length < 2 || isRecording) return;
    HapticFeedback.lightImpact();
    selectedCameraIdx = selectedCameraIdx == 0 ? 1 : 0;
    isWideMode = false;
    initCamera(cameras[selectedCameraIdx]);
  }

  String _formatDuration(int sec) {
    final m = (sec ~/ 60).toString().padLeft(2, '0');
    final s = (sec % 60).toString().padLeft(2, '0');
    return "$m:$s";
  }

  @override
  void dispose() {
    _recordTimer?.cancel();
    _segmenter.close();
    _zoomAnimController.dispose();
    controller?.dispose();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) {
    if (controller == null || !controller!.value.isInitialized) {
      return const Scaffold(
        backgroundColor: Colors.black,
        body: Center(child: CircularProgressIndicator(color: Colors.amber)),
      );
    }

    bool isDepth = (currentMode == 'CINEMATIC' || currentMode == 'PORTRAIT');
    bool isVideo = (currentMode == 'CINEMATIC' ||
        currentMode == 'VIDEO' ||
        currentMode == 'SLO-MO' ||
        currentMode == 'TIME-LAPSE');

    double currentFStop = fStops[selectedFStopIndex];
    double blurStrength =
        ((fStops.length - 1 - selectedFStopIndex) / (fStops.length - 1)) *
            7.5;
    double activeMaxZoom =
        isDepth ? 2.5.clamp(1.0, hardwareMaxZoom) : hardwareMaxZoom;

    double targetRatio =
        aspectRatio == '1:1' ? 1.0 : (aspectRatio == '16:9' ? (9 / 16) : (3 / 4));

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: AspectRatio(
              aspectRatio: targetRatio,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  return GestureDetector(
                    onTapDown: (d) => onTapFocus(d, constraints),
                    onVerticalDragEnd: (d) {
                      if (d.primaryVelocity != null &&
                          d.primaryVelocity! > 300) {
                        setState(() => showGlassMenu = true);
                      } else if (d.primaryVelocity != null &&
                          d.primaryVelocity! < -300) {
                        setState(() => showGlassMenu = false);
                      }
                    },
                    onScaleStart: (_) => _baseScaleZoom = currentZoom,
                    onScaleUpdate: (d) {
                      if (d.scale != 1.0) directZoom(_baseScaleZoom * d.scale);
                    },
                    onHorizontalDragEnd: (d) {
                      if (d.primaryVelocity == null) return;
                      int idx = modes.indexOf(currentMode);
                      if (d.primaryVelocity! < -250 && idx < modes.length - 1) {
                        switchMode(modes[idx + 1]);
                      } else if (d.primaryVelocity! > 250 && idx > 0) {
                        switchMode(modes[idx - 1]);
                      }
                    },
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        RepaintBoundary(
                          key: _previewKey,
                          child: AnimatedScale(
                            scale: isWideMode && !hasUltraWideLens ? 0.85 : 1.0,
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOutCubic,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(28),
                              child: ColorFiltered(
                                colorFilter: ColorFilter.matrix(
                                  List<double>.from(
                                      iPhoneStyles[selectedFilterIndex]
                                          ['matrix']),
                                ),
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    CameraPreview(controller!),
                                    if (currentMode == 'CINEMATIC' &&
                                        blurStrength > 0.2)
                                      ShaderMask(
                                        shaderCallback: (rect) =>
                                            RadialGradient(
                                          center: Alignment(
                                            ((focusPoint?.dx ?? 0.5) * 2) - 1,
                                            ((focusPoint?.dy ?? 0.45) * 2) - 1,
                                          ),
                                          radius: 0.42,
                                          colors: const [
                                            Colors.transparent,
                                            Colors.black
                                          ],
                                          stops: const [0.55, 1.0],
                                        ).createShader(rect),
                                        blendMode: BlendMode.dstIn,
                                        child: BackdropFilter(
                                          filter: ui.ImageFilter.blur(
                                              sigmaX: blurStrength,
                                              sigmaY: blurStrength),
                                          child: Container(
                                              color: Colors.black
                                                  .withOpacity(0.05)),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (showGrid)
                          IgnorePointer(
                            child: CustomPaint(painter: _GridPainter()),
                          ),
                        if (currentMode == 'PANO')
                          Center(
                            child: Container(
                              height: 44,
                              margin:
                                  const EdgeInsets.symmetric(horizontal: 16),
                              decoration: BoxDecoration(
                                border: Border.all(
                                    color: Colors.amber.withOpacity(0.7)),
                                color: Colors.black26,
                              ),
                              child: const Row(
                                children: [
                                  SizedBox(width: 12),
                                  Icon(Icons.arrow_forward_rounded,
                                      color: Colors.amber),
                                  Expanded(
                                    child: Divider(
                                        color: Colors.amber, thickness: 1.5),
                                  ),
                                  SizedBox(width: 12),
                                ],
                              ),
                            ),
                          ),
                        if ((showFocusBox || isDepth) && focusPoint != null)
                          Positioned(
                            left: (focusPoint!.dx * constraints.maxWidth) - 38,
                            top: (focusPoint!.dy * constraints.maxHeight) - 38,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 76,
                                  height: 76,
                                  decoration: BoxDecoration(
                                    border: Border.all(
                                        color: Colors.amber, width: 1.5),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                SizedBox(
                                  height: 95,
                                  width: 24,
                                  child: RotatedBox(
                                    quarterTurns: 3,
                                    child: SliderTheme(
                                      data: SliderTheme.of(context).copyWith(
                                        trackHeight: 1.5,
                                        thumbShape: const RoundSliderThumbShape(
                                            enabledThumbRadius: 6),
                                      ),
                                      child: Slider(
                                        value: currentExposure.clamp(
                                            minExposure, maxExposure),
                                        min: minExposure,
                                        max: maxExposure,
                                        activeColor: Colors.amber,
                                        inactiveColor: Colors.white38,
                                        onChanged: _setExposure,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (countdown > 0)
                          Center(
                            child: Text(
                              "$countdown",
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 84,
                                fontWeight: FontWeight.bold,
                                shadows: [
                                  Shadow(blurRadius: 16, color: Colors.black)
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      IOS26LiquidGlass(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 4),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            GestureDetector(
                              onTap: () => setState(
                                  () => flashState = (flashState + 1) % 3),
                              child: Container(
                                width: 32,
                                height: 32,
                                decoration: BoxDecoration(
                                  color: flashState == 2
                                      ? Colors.amber
                                      : Colors.transparent,
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  flashState == 0
                                      ? Icons.bolt_outlined
                                      : (flashState == 1
                                          ? Icons.flash_auto
                                          : Icons.bolt),
                                  color: flashState == 2
                                      ? Colors.black
                                      : (flashState == 1
                                          ? Colors.amber
                                          : Colors.white),
                                  size: 18,
                                ),
                              ),
                            ),
                            if (!isVideo) ...[
                              const SizedBox(width: 4),
                              GestureDetector(
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  setState(() => livePhotoOn = !livePhotoOn);
                                },
                                child: Container(
                                  width: 32,
                                  height: 32,
                                  decoration: BoxDecoration(
                                    color: livePhotoOn
                                        ? Colors.amber.withOpacity(0.22)
                                        : Colors.transparent,
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    Icons.motion_photos_on_rounded,
                                    color: livePhotoOn
                                        ? Colors.amber
                                        : Colors.white60,
                                    size: 19,
                                  ),
                                ),
                              ),
                            ],
                            if (isDepth) ...[
                              const SizedBox(width: 4),
                              GestureDetector(
                                onTap: () => setState(() =>
                                    showApertureBar = !showApertureBar),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 5),
                                  decoration: BoxDecoration(
                                    color: showApertureBar
                                        ? Colors.amber
                                        : Colors.white12,
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  child: Text(
                                    "ƒ${currentFStop.toStringAsFixed(currentFStop % 1 == 0 ? 0 : 1)}",
                                    style: TextStyle(
                                      color: showApertureBar
                                          ? Colors.black
                                          : Colors.amber,
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (isRecording)
                        IOS26LiquidGlass(
                          customTint: Colors.red.withOpacity(0.85),
                          child: Text(
                            _formatDuration(recordSeconds),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      IOS26LiquidGlass(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (isVideo)
                              GestureDetector(
                                onTap: () {
                                  if (isRecording) return;
                                  setState(() => selectedFps =
                                      selectedFps == 60 ? 30 : 60);
                                  initCamera(cameras[selectedCameraIdx]);
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6),
                                  child: Text(
                                    "HD•$selectedFps",
                                    style: const TextStyle(
                                      color: Colors.amber,
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ),
                            GestureDetector(
                              onTap: () => setState(
                                  () => showStylesBar = !showStylesBar),
                              child: Container(
                                width: 32,
                                height: 32,
                                decoration: BoxDecoration(
                                  color: showStylesBar
                                      ? Colors.amber
                                      : Colors.transparent,
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  Icons.filter_vintage_outlined,
                                  color: showStylesBar
                                      ? Colors.black
                                      : Colors.white,
                                  size: 18,
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            GestureDetector(
                              onTap: () => setState(
                                  () => showGlassMenu = !showGlassMenu),
                              child: Container(
                                width: 32,
                                height: 32,
                                decoration: BoxDecoration(
                                  color: showGlassMenu
                                      ? Colors.amber
                                      : Colors.white12,
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  Icons.more_horiz_rounded,
                                  color: showGlassMenu
                                      ? Colors.black
                                      : Colors.white,
                                  size: 19,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (showGlassMenu)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: IOS26LiquidGlass(
                        borderRadius: 24,
                        padding: const EdgeInsets.all(12),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _menuPill(
                              aspectRatio,
                              Icons.aspect_ratio_rounded,
                              true,
                              () => setState(() => aspectRatio =
                                  aspectRatio == '4:3'
                                      
                                      ? '16:9'
                                  : (aspectRatio == '16:9'
                                      ? '1:1'
                                      : '4:3')),
                            ),
                            const SizedBox(width: 10),
                            _menuPill(
                              timerSeconds == 0 ? 'Timer' : '${timerSeconds}s',
                              Icons.timer_outlined,
                              timerSeconds > 0,
                              () => setState(() => timerSeconds =
                                  timerSeconds == 0
                                      ? 3
                                      : (timerSeconds == 3 ? 10 : 0)),
                            ),
                            const SizedBox(width: 10),
                            _menuPill(
                              'Grid',
                              Icons.grid_3x3_rounded,
                              showGrid,
                              () => setState(() => showGrid = !showGrid),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (showStylesBar)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: IOS26LiquidGlass(
                        borderRadius: 22,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 6),
                        child: SizedBox(
                          height: 30,
                          child: ListView.builder(
                            scrollDirection: Axis.horizontal,
                            shrinkWrap: true,
                            itemCount: iPhoneStyles.length,
                            itemBuilder: (context, index) {
                              bool sel = selectedFilterIndex == index;
                              return GestureDetector(
                                onTap: () =>
                                    setState(() => selectedFilterIndex = index),
                                child: Container(
                                  margin:
                                      const EdgeInsets.symmetric(horizontal: 4),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 11),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: sel ? Colors.amber : Colors.white10,
                                    borderRadius: BorderRadius.circular(15),
                                  ),
                                  child: Text(
                                    iPhoneStyles[index]['name'],
                                    style: TextStyle(
                                      color: sel ? Colors.black : Colors.white,
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          SafeArea(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding:
                    const EdgeInsets.only(bottom: 12, left: 14, right: 14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (isDepth && showApertureBar)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: IOS26LiquidGlass(
                          isSelected: true,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 4),
                          child: SizedBox(
                            width: 240,
                            height: 32,
                            child: ListView.builder(
                              scrollDirection: Axis.horizontal,
                              itemCount: fStops.length,
                              itemBuilder: (context, idx) {
                                bool act = selectedFStopIndex == idx;
                                return GestureDetector(
                                  onTap: () =>
                                      setState(() => selectedFStopIndex = idx),
                                  child: Container(
                                    width: 42,
                                    alignment: Alignment.center,
                                    child: Text(
                                      "ƒ${fStops[idx].toStringAsFixed(fStops[idx] % 1 == 0 ? 0 : 1)}",
                                      style: TextStyle(
                                        color:
                                            act ? Colors.amber : Colors.white70,
                                        fontSize: 11,
                                        fontWeight: act
                                            ? FontWeight.bold
                                            : FontWeight.normal,
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                      ),
                    if (showZoomDial)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: IOS26LiquidGlass(
                          isSelected: true,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 2),
                          child: SizedBox(
                            width: 230,
                            height: 28,
                            child: Slider(
                              value: currentZoom.clamp(1.0, activeMaxZoom),
                              min: 1.0,
                              max: activeMaxZoom,
                              activeColor: Colors.amber,
                              inactiveColor: Colors.white30,
                              onChanged: directZoom,
                            ),
                          ),
                        ),
                      ),
                    GestureDetector(
                      onLongPress: () {
                        HapticFeedback.mediumImpact();
                        setState(() => showZoomDial = !showZoomDial);
                      },
                      child: IOS26LiquidGlass(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 4),
                        child: isDepth
                            ? Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _zoomChip(
                                      '1x',
                                      (currentZoom - 1.0).abs() < 0.1,
                                      () => smoothZoomTo(1.0)),
                                  _zoomChip(
                                      '2x',
                                      (currentZoom - 2.0).abs() < 0.1,
                                      () => smoothZoomTo(2.0)),
                                  _zoomChip(
                                      '2.5x',
                                      (currentZoom - 2.5).abs() < 0.1,
                                      () => smoothZoomTo(2.5)),
                                ],
                              )
                            : Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _zoomChip('0.5x', isWideMode,
                                      () => smoothZoomTo(0.5, wide: true)),
                                  _zoomChip(
                                      '1x',
                                      !isWideMode &&
                                          (currentZoom - 1.0).abs() < 0.1,
                                      () => smoothZoomTo(1.0)),
                                  _zoomChip(
                                      '2x',
                                      !isWideMode &&
                                          (currentZoom - 2.0).abs() < 0.1,
                                      () => smoothZoomTo(2.0)),
                                  _zoomChip(
                                      '5x',
                                      !isWideMode &&
                                          (currentZoom - 5.0).abs() < 0.1,
                                      () => smoothZoomTo(5.0)),
                                  _zoomChip(
                                      '10x',
                                      !isWideMode &&
                                          (currentZoom - 10.0).abs() < 0.1,
                                      () => smoothZoomTo(10.0)),
                                ],
                              ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        GestureDetector(
                          onTap: () {
                            if (lastMediaPath != null) {
                              showDialog(
                                context: context,
                                builder: (_) => Dialog(
                                  backgroundColor: Colors.black,
                                  child: Image.file(File(lastMediaPath!)),
                                ),
                              );
                            }
                          },
                          child: IOS26LiquidGlass(
                            padding: EdgeInsets.zero,
                            borderRadius: 26,
                            child: Container(
                              width: 50,
                              height: 50,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                image: lastMediaPath != null
                                    ? DecorationImage(
                                        image: FileImage(File(lastMediaPath!)),
                                        fit: BoxFit.cover)
                                    : null,
                              ),
                              child: lastMediaPath == null
                                  ? const Icon(Icons.photo_library_outlined,
                                      color: Colors.white, size: 22)
                                  : null,
                            ),
                          ),
                        ),
                        GestureDetector(
                          onTap: () {
                            if (isVideo) {
                              isRecording ? stopVideo() : startVideo();
                            } else {
                              triggerShutter();
                            }
                          },
                          onLongPressStart: (d) {
                            if (!isVideo) {
                              isQuickTake = true;
                              dragStartY = d.globalPosition.dy;
                              zoomAtDragStart = currentZoom;
                              startVideo();
                            }
                          },
                          onLongPressMoveUpdate: (d) {
                            if (isQuickTake && isRecording) {
                              double deltaY = dragStartY - d.globalPosition.dy;
                              directZoom((zoomAtDragStart + (deltaY / 45.0))
                                  .clamp(1.0, activeMaxZoom));
                            }
                          },
                          onLongPressEnd: (_) {
                            if (isQuickTake && isRecording) stopVideo();
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 140),
                            width: isRecording ? 80 : 74,
                            height: isRecording ? 80 : 74,
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: isRecording
                                    ? Colors.redAccent
                                    : Colors.white,
                                width: 3.5,
                              ),
                            ),
                            child: Container(
                              decoration: BoxDecoration(
                                color: (isVideo || isRecording)
                                    ? Colors.red
                                    : Colors.white,
                                shape: isRecording
                                    ? BoxShape.rectangle
                                    : BoxShape.circle,
                                borderRadius: isRecording
                                    ? BorderRadius.circular(14)
                                    : null,
                              ),
                              child: _isBusy
                                  ? const Padding(
                                      padding: EdgeInsets.all(18),
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2, color: Colors.black),
                                    )
                                  : null,
                            ),
                          ),
                        ),
                        GestureDetector(
                          onTap: flipCamera,
                          child: const IOS26LiquidGlass(
                            padding: EdgeInsets.zero,
                            borderRadius: 26,
                            child: SizedBox(
                              width: 50,
                              height: 50,
                              child: Icon(Icons.cached_rounded,
                                  color: Colors.white, size: 24),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    IOS26LiquidGlass(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 5),
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: modes.map((mode) {
                            bool sel = currentMode == mode;
                            return GestureDetector(
                              onTap: () => switchMode(mode),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 220),
                                curve: Curves.easeOutCubic,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 11, vertical: 6),
                                decoration: BoxDecoration(
                                  color: sel
                                      ? Colors.white.withOpacity(0.24)
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(18),
                                  border: sel
                                      ? Border.all(
                                          color: Colors.white.withOpacity(0.35),
                                          width: 0.8)
                                      : null,
                                ),
                                child: Text(
                                  mode,
                                  style: TextStyle(
                                    color: sel ? Colors.amber : Colors.white70,
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _menuPill(
      String label, IconData icon, bool active, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: active ? Colors.amber : Colors.white12,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            Icon(icon, color: active ? Colors.black : Colors.white, size: 15),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                color: active ? Colors.black : Colors.white,
                fontSize: 11,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _zoomChip(String label, bool isSelected, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        margin: const EdgeInsets.symmetric(horizontal: 3),
        width: 34,
        height: 34,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color:
              isSelected ? Colors.white.withOpacity(0.26) : Colors.transparent,
          shape: BoxShape.circle,
        ),
        child: Text(
          label,
          style: TextStyle(
            color: isSelected ? Colors.amber : Colors.white,
            fontSize: 11,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }
}

class _GridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withOpacity(0.26)
      ..strokeWidth = 0.8;
    canvas.drawLine(
        Offset(size.width / 3, 0), Offset(size.width / 3, size.height), paint);
    canvas.drawLine(Offset(2 * size.width / 3, 0),
        Offset(2 * size.width / 3, size.height), paint);
    canvas.drawLine(
        Offset(0, size.height / 3), Offset(size.width, size.height / 3), paint);
    canvas.drawLine(Offset(0, 2 * size.height / 3),
                    Offset(size.width, 2 * size.height / 3), paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
  
