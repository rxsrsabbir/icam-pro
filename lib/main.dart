import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:gal/gal.dart';
import 'package:google_mlkit_selfie_segmentation/google_mlkit_selfie_segmentation.dart';
import 'package:path_provider/path_provider.dart';

List<CameraDescription> cameras = [];

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  cameras = await availableCameras();
  runApp(const MaterialApp(
    debugShowCheckedModeBanner: false,
    home: IPhone26SmoothZoomCamera(),
  ));
}

class LiquidGlassPill extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final Color tintColor;
  final bool highlightBorder;

  const LiquidGlassPill({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    this.borderRadius = 30,
    this.tintColor = const Color(0x381C1C1E),
    this.highlightBorder = false,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 18.0, sigmaY: 18.0),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: tintColor,
            borderRadius: BorderRadius.circular(borderRadius),
            border: Border.all(
              color: highlightBorder
                  ? Colors.amber.withOpacity(0.75)
                  : Colors.white.withOpacity(0.22),
              width: 1.0,
            ),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Colors.white.withOpacity(0.18),
                Colors.white.withOpacity(0.04),
              ],
            ),
          ),
          child: child,
        ),
      ),
    );
  }
}

class IPhone26SmoothZoomCamera extends StatefulWidget {
  const IPhone26SmoothZoomCamera({super.key});

  @override
  State<IPhone26SmoothZoomCamera> createState() =>
      _IPhone26SmoothZoomCameraState();
}

class _IPhone26SmoothZoomCameraState extends State<IPhone26SmoothZoomCamera>
    with SingleTickerProviderStateMixin {
  CameraController? controller;
  int selectedCameraIdx = 0;

  final List<String> modes = ['CINEMATIC', 'VIDEO', 'PHOTO', 'PORTRAIT'];
  String currentMode = 'PHOTO';
  double currentZoom = 1.0;
  double hardwareMinZoom = 1.0;
  double hardwareMaxZoom = 10.0;
  bool isWideMode = false;
  bool hasUltraWideLens = false;

  late AnimationController _zoomAnimController;
  Animation<double>? _zoomAnimation;
  bool _isSettingHardwareZoom = false;
  double _baseScaleZoom = 1.0;

  final SelfieSegmenter _segmenter = SelfieSegmenter(
    mode: SegmenterMode.single,
    enableRawSizeMask: true,
  );
  bool _isProcessingPortrait = false;

  final List<double> fStops = [1.4, 1.8, 2.0, 2.8, 4.0, 5.6, 8.0, 11.0, 16.0];
  int selectedFStopIndex = 0;
  bool showApertureSlider = true;
  Offset focusPoint = const Offset(0.5, 0.45);

  bool isRecording = false;
  bool isQuickTake = false;
  int selectedFps = 60;
  double dragStartY = 0.0;
  double zoomAtDragStart = 1.0;

  FlashMode flashMode = FlashMode.off;
  bool showFilterBar = false;
  String? lastMediaPath;
  final GlobalKey _previewKey = GlobalKey();

  int selectedFilterIndex = 1;
  final List<Map<String, dynamic>> iPhoneFilters = [
    {
      'name': 'Original',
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
        1.16, -0.04, -0.02, 0, 6,
        -0.03, 1.12, -0.03, 0, 5,
        -0.02, -0.04, 1.18, 0, 8,
        0, 0, 0, 1, 0,
      ]
    },
    {
      'name': 'Vivid Warm',
      'matrix': <double>[
        1.20, 0.02, -0.04, 0, 10,
        -0.02, 1.12, -0.02, 0, 6,
        -0.04, -0.04, 1.04, 0, 0,
        0, 0, 0, 1, 0,
      ]
    },
    {
      'name': 'Vivid Cool',
      'matrix': <double>[
        1.06, -0.03, 0.02, 0, 0,
        -0.02, 1.12, 0.02, 0, 5,
        0.02, 0.04, 1.22, 0, 12,
        0, 0, 0, 1, 0,
      ]
    },
    {
      'name': 'Studio Light',
      'matrix': <double>[
        1.14, 0.02, 0.01, 0, 14,
        0.01, 1.14, 0.01, 0, 14,
        0.01, 0.02, 1.15, 0, 14,
        0, 0, 0, 1, 0,
      ]
    },
    {
      'name': 'Dramatic',
      'matrix': <double>[
        1.24, -0.07, -0.07, 0, -8,
        -0.07, 1.24, -0.07, 0, -8,
        -0.07, -0.07, 1.24, 0, -8,
        0, 0, 0, 1, 0,
      ]
    },
  ];
  
@override
  void initState() {
    super.initState();
    _zoomAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
    )..addListener(() {
        if (_zoomAnimation != null) {
          _applyHardwareZoom(_zoomAnimation!.value);
        }
      });

    if (cameras.isNotEmpty) {
      initCamera(cameras[selectedCameraIdx]);
    }
  }

  Future<void> initCamera(CameraDescription cameraDescription) async {
    await controller?.dispose();
    bool isVideoType = (currentMode == 'VIDEO' || currentMode == 'CINEMATIC');

    controller = CameraController(
      cameraDescription,
      isVideoType ? ResolutionPreset.veryHigh : ResolutionPreset.max,
      enableAudio: false,
      fps: isVideoType ? selectedFps : 30,
    );

    try {
      await controller!.initialize();
      hardwareMinZoom = await controller!.getMinZoomLevel();
      double rawMax = await controller!.getMaxZoomLevel();
      hardwareMaxZoom = rawMax > 10.0 ? 10.0 : rawMax;
      hasUltraWideLens = hardwareMinZoom < 0.9;

      if (currentMode == 'CINEMATIC' || currentMode == 'PORTRAIT') {
        currentZoom = 2.5.clamp(1.0, hardwareMaxZoom);
        showApertureSlider = true;
      } else {
        currentZoom = 1.0.clamp(hardwareMinZoom, hardwareMaxZoom);
        showApertureSlider = false;
      }
      await controller!.setZoomLevel(currentZoom);

      if (mounted) setState(() {});
    } catch (e) {
      debugPrint("Camera Init Error: $e");
    }
  }

  Future<void> _applyHardwareZoom(double zoomValue) async {
    if (controller == null || !controller!.value.isInitialized) return;
    setState(() => currentZoom = zoomValue);

    if (_isSettingHardwareZoom) return;
    _isSettingHardwareZoom = true;
    try {
      await controller!.setZoomLevel(zoomValue);
    } catch (_) {
    } finally {
      _isSettingHardwareZoom = false;
    }
  }

  void smoothZoomTo(double targetZoom, {bool wide = false}) {
    if (controller == null || !controller!.value.isInitialized) return;
    bool isDepth = (currentMode == 'CINEMATIC' || currentMode == 'PORTRAIT');

    double finalTarget;
    if (isDepth) {
      isWideMode = false;
      double maxAllowed = 2.5.clamp(1.0, hardwareMaxZoom);
      finalTarget = targetZoom.clamp(1.0, maxAllowed);
    } else {
      isWideMode = wide;
      if (wide) {
        finalTarget = hasUltraWideLens ? hardwareMinZoom : 1.0;
      } else {
        finalTarget = targetZoom.clamp(1.0, hardwareMaxZoom);
      }
    }

    _zoomAnimation = Tween<double>(begin: currentZoom, end: finalTarget).animate(
      CurvedAnimation(parent: _zoomAnimController, curve: Curves.easeOutCubic),
    );
    _zoomAnimController.forward(from: 0.0);
  }

  void directSmoothZoom(double targetZoom) {
    if (controller == null || !controller!.value.isInitialized) return;
    _zoomAnimController.stop();
    bool isDepth = (currentMode == 'CINEMATIC' || currentMode == 'PORTRAIT');
    double maxAllowed =
        isDepth ? 2.5.clamp(1.0, hardwareMaxZoom) : hardwareMaxZoom;

    setState(() => isWideMode = false);
    _applyHardwareZoom(targetZoom.clamp(1.0, maxAllowed));
  }

  void switchMode(String newMode) {
    if (currentMode == newMode || isRecording) return;
    setState(() {
      currentMode = newMode;
      isWideMode = false;
    });
    initCamera(cameras[selectedCameraIdx]);
  }

  Future<void> onTapFocus(
      TapDownDetails details, BoxConstraints constraints) async {
    if (controller == null || !controller!.value.isInitialized) return;
    final offset = Offset(
      details.localPosition.dx / constraints.maxWidth,
      details.localPosition.dy / constraints.maxHeight,
    );
    setState(() => focusPoint = offset);
    try {
      await controller!.setFocusPoint(offset);
      await controller!.setExposurePoint(offset);
    } catch (_) {}
  }
  Future<String> _processTrueIPhonePortrait(
      String rawPath, double blurSigma) async {
    final inputImage = InputImage.fromFilePath(rawPath);
    final mask = await _segmenter.processImage(inputImage);

    final bytes = await File(rawPath).readAsBytes();
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    final ui.Image originalImg = frame.image;

    final int w = originalImg.width;
    final int h = originalImg.height;

    final recorder = ui.PictureRecorder();
    final canvas =
        Canvas(recorder, Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()));

    final List<double> baseMatrix =
        List<double>.from(iPhoneFilters[selectedFilterIndex]['matrix']);
    final Paint sharpSubjectPaint = Paint()
      ..filterQuality = FilterQuality.high
      ..isAntiAlias = true
      ..colorFilter = ColorFilter.matrix(baseMatrix);

    if (blurSigma > 0.3) {
      final Paint blurPaint = Paint()
        ..imageFilter = ui.ImageFilter.blur(
            sigmaX: blurSigma * 3.2, sigmaY: blurSigma * 3.2)
        ..colorFilter = ColorFilter.matrix(baseMatrix);
      canvas.drawImage(originalImg, Offset.zero, blurPaint);
    } else {
      canvas.drawImage(originalImg, Offset.zero, sharpSubjectPaint);
    }

    if (mask != null && blurSigma > 0.3) {
      final int mw = mask.width;
      final int mh = mask.height;
      final Uint8List rgbaBytes = Uint8List(mw * mh * 4);

      for (int i = 0; i < mw * mh; i++) {
        double conf = mask.confidences[i];
        int alpha;
        if (conf >= 0.22) {
          alpha = 255;
        } else if (conf > 0.08) {
          alpha = ((conf / 0.22) * 255).clamp(0, 255).toInt();
        } else {
          alpha = 0;
        }
        rgbaBytes[i * 4] = 255;
        rgbaBytes[i * 4 + 1] = 255;
        rgbaBytes[i * 4 + 2] = 255;
        rgbaBytes[i * 4 + 3] = alpha;
      }

      final Completer<ui.Image> maskCompleter = Completer();
      ui.decodeImageFromPixels(
        rgbaBytes,
        mw,
        mh,
        ui.PixelFormat.rgba8888,
        (ui.Image img) => maskCompleter.complete(img),
      );
      final ui.Image maskImg = await maskCompleter.future;

      canvas.saveLayer(
          Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), Paint());
      canvas.drawImage(originalImg, Offset.zero, sharpSubjectPaint);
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
    final ui.Image finalImage = await picture.toImage(w, h);
    final byteData =
        await finalImage.toByteData(format: ui.ImageByteFormat.png);

    final dir = await getTemporaryDirectory();
    final outPath =
        '${dir.path}/iCam_Portrait_${DateTime.now().millisecondsSinceEpoch}.png';
    await File(outPath).writeAsBytes(byteData!.buffer.asUint8List());
    return outPath;
  }

  Future<void> capturePhoto() async {
    if (controller == null ||
        !controller!.value.isInitialized ||
        isRecording ||
        _isProcessingPortrait) return;

    try {
      final XFile rawFile = await controller!.takePicture();

      if (currentMode == 'PORTRAIT') {
        setState(() => _isProcessingPortrait = true);
        double blurSigma =
            ((fStops.length - 1 - selectedFStopIndex) / (fStops.length - 1)) *
                7.5;
        final String processedPath =
            await _processTrueIPhonePortrait(rawFile.path, blurSigma);
        await Gal.putImage(processedPath);
        setState(() {
          lastMediaPath = processedPath;
          _isProcessingPortrait = false;
        });
      } else if (selectedFilterIndex != 0 || isWideMode) {
        RenderRepaintBoundary boundary = _previewKey.currentContext!
            .findRenderObject() as RenderRepaintBoundary;
        ui.Image image = await boundary.toImage(pixelRatio: 3.5);
        final byteData =
            await image.toByteData(format: ui.ImageByteFormat.png);

        final dir = await getTemporaryDirectory();
        final filePath =
            '${dir.path}/iCam_${DateTime.now().millisecondsSinceEpoch}.png';
        await File(filePath).writeAsBytes(byteData!.buffer.asUint8List());

        await Gal.putImage(filePath);
        setState(() => lastMediaPath = filePath);
      } else {
        await Gal.putImage(rawFile.path);
        setState(() => lastMediaPath = rawFile.path);
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('Saved to Photos'),
              duration: Duration(milliseconds: 600)),
        );
      }
    } catch (e) {
      setState(() => _isProcessingPortrait = false);
      debugPrint("Photo Error: $e");
    }
  }

  Future<void> startVideoRecording() async {
    if (controller == null || isRecording) return;
    try {
      await controller!.startVideoRecording();
      setState(() => isRecording = true);
    } catch (e) {
      debugPrint("Start Video Error: $e");
    }
  }

  Future<void> stopVideoRecording() async {
    if (controller == null || !isRecording) return;
    try {
      final XFile videoFile = await controller!.stopVideoRecording();
      await Gal.putVideo(videoFile.path);
      setState(() {
        isRecording = false;
        isQuickTake = false;
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('Video Saved'),
              duration: Duration(milliseconds: 800)),
        );
      }
    } catch (e) {
      debugPrint("Stop Video Error: $e");
    }
  }

  void toggleFlash() async {
    if (controller == null) return;
    flashMode = flashMode == FlashMode.off ? FlashMode.torch : FlashMode.off;
    await controller!.setFlashMode(flashMode);
    setState(() {});
  }

  void flipCamera() {
    if (cameras.length < 2 || isRecording) return;
    selectedCameraIdx = selectedCameraIdx == 0 ? 1 : 0;
    isWideMode = false;
    initCamera(cameras[selectedCameraIdx]);
  }

  @override
  void dispose() {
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

    bool isDepthMode =
        (currentMode == 'CINEMATIC' || currentMode == 'PORTRAIT');
    bool isVideoStyleMode =
        (currentMode == 'CINEMATIC' || currentMode == 'VIDEO');

    double currentFStop = fStops[selectedFStopIndex];
    double blurStrength =
        ((fStops.length - 1 - selectedFStopIndex) / (fStops.length - 1)) *
            7.5;
    double activeMaxZoom =
        isDepthMode ? 2.5.clamp(1.0, hardwareMaxZoom) : hardwareMaxZoom;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              return GestureDetector(
                onTapDown: (details) => onTapFocus(details, constraints),
                onScaleStart: (_) {
                  _baseScaleZoom = currentZoom;
                },
                onScaleUpdate: (details) {
                  if (details.scale != 1.0) {
                    directSmoothZoom(_baseScaleZoom * details.scale);
                  }
                },
                onHorizontalDragEnd: (details) {
                  if (details.primaryVelocity == null) return;
                  int currentIndex = modes.indexOf(currentMode);
                  if (details.primaryVelocity! < -250 &&
                      currentIndex < modes.length - 1) {
                    switchMode(modes[currentIndex + 1]);
                  } else if (details.primaryVelocity! > 250 &&
                      currentIndex > 0) {
                    switchMode(modes[currentIndex - 1]);
                  }
                },
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    RepaintBoundary(
                      key: _previewKey,
                      child: Center(
                        child: AnimatedScale(
                          scale: isWideMode && !hasUltraWideLens ? 0.85 : 1.0,
                          duration: const Duration(milliseconds: 240),
                          curve: Curves.easeOutCubic,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(28),
                            child: ColorFiltered(
                              colorFilter: ColorFilter.matrix(
                                List<double>.from(
                                    iPhoneFilters[selectedFilterIndex]
                                        ['matrix']),
                              ),
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  CameraPreview(controller!),
                                  if (currentMode == 'CINEMATIC' &&
                                      blurStrength > 0.2)
                                    Positioned.fill(
                                      child: ShaderMask(
                                        shaderCallback: (rect) {
                                          return RadialGradient(
                                            center: Alignment(
                                              (focusPoint.dx * 2) - 1,
                                              (focusPoint.dy * 2) - 1,
                                            ),
                                            radius: 0.42,
                                            colors: const [
                                              Colors.transparent,
                                              Colors.black
                                            ],
                                            stops: const [0.55, 1.0],
                                          ).createShader(rect);
                                        },
                                        blendMode: BlendMode.dstIn,
                                        child: BackdropFilter(
                                          filter: ui.ImageFilter.blur(
                                            sigmaX: blurStrength,
                                            sigmaY: blurStrength,
                                          ),
                                          child: Container(
                                              color: Colors.black
                                                  .withOpacity(0.06)),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (isDepthMode)
                      Positioned(
                        left: (focusPoint.dx * constraints.maxWidth) - 42,
                        top: (focusPoint.dy * constraints.maxHeight) - 42,
                        child: IgnorePointer(
                          child: Container(
                            width: 84,
                            height: 84,
                            decoration: BoxDecoration(
                              border: Border.all(
                                  color: Colors.amber.withOpacity(0.9),
                                  width: 1.5),
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      LiquidGlassPill(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 4),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            GestureDetector(
                              onTap: toggleFlash,
                              child: Container(
                                width: 34,
                                height: 34,
                                decoration: BoxDecoration(
                                  color: flashMode == FlashMode.torch
                                      ? Colors.amber
                                      : Colors.transparent,
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  flashMode == FlashMode.off
                                      ? Icons.bolt_outlined
                                      : Icons.bolt,
                                  color: flashMode == FlashMode.off
                                      ? Colors.white
                                      : Colors.black,
                                  size: 20,
                                ),
                              ),
                            ),
                            if (isDepthMode) ...[
                              const SizedBox(width: 6),
                              GestureDetector(
                                onTap: () => setState(() =>
                                    showApertureSlider = !showApertureSlider),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: showApertureSlider
                                        ? Colors.amber
                                        : Colors.white12,
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: Text(
                                    "ƒ ${currentFStop.toStringAsFixed(currentFStop % 1 == 0 ? 0 : 1)}",
                                    style: TextStyle(
                                      color: showApertureSlider
                                          ? Colors.black
                                          : Colors.amber,
                                      fontSize: 12,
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
                        LiquidGlassPill(
                          tintColor: Colors.red.withOpacity(0.8),
                          child: Text(
                            "REC • ${currentZoom.toStringAsFixed(1)}x",
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      LiquidGlassPill(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (isVideoStyleMode) ...[
                              GestureDetector(
                                onTap: () {
                                  if (isRecording) return;
                                  setState(() => selectedFps =
                                      selectedFps == 60 ? 30 : 60);
                                  initCamera(cameras[selectedCameraIdx]);
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 4),
                                  child: Text(
                                    "HD • $selectedFps",
                                    style: const TextStyle(
                                      color: Colors.amber,
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ),
                              Container(
                                  width: 1, height: 16, color: Colors.white24),
                            ],
                            GestureDetector(
                              onTap: () => setState(
                                  () => showFilterBar = !showFilterBar),
                              child: Container(
                                width: 34,
                                height: 34,
                                decoration: BoxDecoration(
                                  color: showFilterBar
                                      ? Colors.amber
                                      : Colors.transparent,
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  Icons.filter_vintage_outlined,
                                  color: showFilterBar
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
                  if (showFilterBar)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: LiquidGlassPill(
                        borderRadius: 22,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 6),
                        child: SizedBox(
                          height: 32,
                          child: ListView.builder(
                            scrollDirection: Axis.horizontal,
                            shrinkWrap: true,
                            itemCount: iPhoneFilters.length,
                            itemBuilder: (context, index) {
                              bool selected = selectedFilterIndex == index;
                              return GestureDetector(
                                onTap: () =>
                                    setState(() => selectedFilterIndex = index),
                                child: Container(
                                  margin:
                                      const EdgeInsets.symmetric(horizontal: 4),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: selected
                                        ? Colors.amber
                                        : Colors.white10,
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  child: Text(
                                    iPhoneFilters[index]['name'],
                                    style: TextStyle(
                                      color: selected
                                          ? Colors.black
                                          : Colors.white,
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
                    const EdgeInsets.only(bottom: 14, left: 16, right: 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (isDepthMode && showApertureSlider)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: LiquidGlassPill(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 6),
                          highlightBorder: true,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                "ƒ ${currentFStop.toStringAsFixed(currentFStop % 1 == 0 ? 0 : 1)}",
                                style: const TextStyle(
                                  color: Colors.amber,
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              SizedBox(
                                width: 250,
                                height: 34,
                                child: ListView.builder(
                                  scrollDirection: Axis.horizontal,
                                  itemCount: fStops.length,
                                  itemBuilder: (context, idx) {
                                    bool active = selectedFStopIndex == idx;
                                    return GestureDetector(
                                      onTap: () => setState(
                                          () => selectedFStopIndex = idx),
                                      child: Container(
                                        width: 38,
                                        alignment: Alignment.center,
                                        child: Column(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            Container(
                                              width: active ? 2.5 : 1.5,
                                              height: active ? 14 : 8,
                                              color: active
                                                  ? Colors.amber
                                                  : Colors.white54,
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              fStops[idx].toStringAsFixed(
                                                  fStops[idx] % 1 == 0 ? 0 : 1),
                                              style: TextStyle(
                                                color: active
                                                    ? Colors.amber
                                                    : Colors.white60,
                                                fontSize: 9,
                                                fontWeight: active
                                                    ? FontWeight.bold
                                                    : FontWeight.normal,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    SizedBox(
                      width: 230,
                      height: 26,
                      child: Slider(
                        value: currentZoom.clamp(1.0, activeMaxZoom),
                        min: 1.0,
                        max: activeMaxZoom,
                        activeColor: Colors.amber,
                        inactiveColor: Colors.white30,
                        onChanged: (val) => directSmoothZoom(val),
                      ),
                    ),
                    LiquidGlassPill(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 6),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: modes.map((mode) {
                          bool isSelected = currentMode == mode;
                          return GestureDetector(
                            onTap: () => switchMode(mode),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 6),
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? Colors.white.withOpacity(0.18)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                mode,
                                style: TextStyle(
                                  color: isSelected
                                      ? Colors.amber
                                      : Colors.white70,
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 0.8,
                                ),
                              ),
                            ),
                          );
                        }).toList(),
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

  Widget _zoomChip(String label, bool isSelected, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        margin: const EdgeInsets.symmetric(horizontal: 3),
        width: 36,
        height: 36,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: isSelected ? Colors.white.withOpacity(0.22) : Colors.transparent,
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
