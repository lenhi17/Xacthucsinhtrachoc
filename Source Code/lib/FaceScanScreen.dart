import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FaceScanScreen extends StatefulWidget {
  final bool isRegisterMode;
  final String accountEmail;

  const FaceScanScreen({
    super.key,
    required this.isRegisterMode,
    required this.accountEmail,
  });

  @override
  State<FaceScanScreen> createState() => _FaceScanScreenState();
}

class _FaceScanScreenState extends State<FaceScanScreen> {
  static const double _scanSize = 290;

  // Điều kiện khung hình & tư thế nghiêm hơn bản gốc
  static const double _maxYawAngle = 9.0; // Quay ngang tối đa 9 độ
  static const double _maxRollAngle = 9.0; // Nghiêng đầu tối đa 9 độ
  static const double _maxPitchAngle = 12.0; // Cúi / ngửa tối đa 12 độ
  static const double _minFaceWidthRatio = 0.34; // Chiều rộng mặt tối thiểu 34%
  static const double _minFaceHeightRatio = 0.25; // Chiều cao mặt tối thiểu 25%
  static const double _minEyeOpenProb = 0.65; // Mắt mở rõ >= 65%
  static const int _requiredValidFrames = 12; // Cần 12 khung hình chuẩn liên tiếp
  static const double _maxAllowedAvgDiff = 0.13; // Cân bằng để tránh rớt oan

  CameraController? _cameraController;
  late final FaceDetector _faceDetector;

  bool _isInitializing = true;
  bool _isProcessingFrame = false;
  bool _isCompleted = false;
  String _statusText = 'Đang khởi tạo camera...';
  String _detailHint = 'Đưa toàn bộ khuôn mặt vào giữa khung tròn';
  int _consecutiveValidFrames = 0;

  String get _accountPrefix {
    final normalized = widget.accountEmail.trim().toLowerCase();
    return 'acc_${base64Url.encode(utf8.encode(normalized))}';
  }

  String get _faceProfileKey => '${_accountPrefix}_face_profile';

  @override
  void initState() {
    super.initState();
    _faceDetector = FaceDetector(
      options: FaceDetectorOptions(
        performanceMode: FaceDetectorMode.accurate,
        enableClassification: true,
        enableLandmarks: true,
        minFaceSize: 0.30,
      ),
    );
    _initCamera();
  }

  Future<void> _initCamera() async {
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        if (!mounted) return;
        setState(() {
          _isInitializing = false;
          _statusText = 'Không tìm thấy camera trên thiết bị';
        });
        return;
      }

      final frontCamera = cameras.firstWhere(
            (c) => c.lensDirection == CameraLensDirection.front,
        orElse: () => cameras.first,
      );

      final controller = CameraController(
        frontCamera,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.nv21,
      );

      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }

      setState(() {
        _cameraController = controller;
        _isInitializing = false;
        _statusText = 'Đưa khuôn mặt vào trong khung hình';
      });

      await controller.startImageStream(_processCameraImage);
    } on CameraException catch (e) {
      if (!mounted) return;
      setState(() {
        _isInitializing = false;
        _statusText = 'Lỗi camera: ${e.description ?? e.code}';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isInitializing = false;
        _statusText = 'Không thể mở camera trước';
      });
    }
  }

  bool _hasCoreFaceLandmarks(Face face) {
    final leftEye = face.landmarks[FaceLandmarkType.leftEye]?.position;
    final rightEye = face.landmarks[FaceLandmarkType.rightEye]?.position;
    final nose = face.landmarks[FaceLandmarkType.noseBase]?.position;
    final leftMouth = face.landmarks[FaceLandmarkType.leftMouth]?.position;
    final rightMouth = face.landmarks[FaceLandmarkType.rightMouth]?.position;

    return leftEye != null &&
        rightEye != null &&
        nose != null &&
        leftMouth != null &&
        rightMouth != null;
  }

  Future<void> _processCameraImage(CameraImage image) async {
    if (_isProcessingFrame || _isCompleted || !mounted) return;
    final controller = _cameraController;
    if (controller == null || !controller.value.isInitialized) return;

    _isProcessingFrame = true;
    try {
      final inputImage = _buildInputImage(image, controller.description);
      if (inputImage == null) {
        _isProcessingFrame = false;
        return;
      }

      final faces = await _faceDetector.processImage(inputImage);
      if (!mounted || _isCompleted) {
        _isProcessingFrame = false;
        return;
      }

      if (faces.isEmpty) {
        _consecutiveValidFrames = 0;
        setState(() {
          _statusText = 'Không tìm thấy khuôn mặt';
          _detailHint = 'Đưa toàn bộ khuôn mặt vào giữa khung tròn';
        });
        _isProcessingFrame = false;
        return;
      }

      if (faces.length > 1) {
        _consecutiveValidFrames = 0;
        setState(() {
          _statusText = 'Chỉ giữ một khuôn mặt trong khung hình';
          _detailHint = 'Đảm bảo không có người khác lọt vào khung';
        });
        _isProcessingFrame = false;
        return;
      }

      final face = faces.first;

      final double faceWidthRatio =
          face.boundingBox.width / max(1.0, image.width.toDouble());
      final double faceHeightRatio =
          face.boundingBox.height / max(1.0, image.height.toDouble());
      if (faceWidthRatio < _minFaceWidthRatio ||
          faceHeightRatio < _minFaceHeightRatio) {
        _consecutiveValidFrames = 0;
        setState(() {
          _statusText = 'Hãy đưa khuôn mặt lại gần hơn';
          _detailHint = 'Hiển thị rõ toàn bộ khuôn mặt trong khung tròn';
        });
        _isProcessingFrame = false;
        return;
      }

      if (!_hasCoreFaceLandmarks(face)) {
        _consecutiveValidFrames = 0;
        setState(() {
          _statusText = 'Chưa thấy rõ các điểm mốc trên mặt';
          _detailHint = 'Giữ rõ mắt, mũi và miệng, tránh che khuất khuôn mặt';
        });
        _isProcessingFrame = false;
        return;
      }

      final double yaw = (face.headEulerAngleY ?? 0).abs();
      final double roll = (face.headEulerAngleZ ?? 0).abs();
      final double pitch = (face.headEulerAngleX ?? 0).abs();
      if (yaw > _maxYawAngle ||
          roll > _maxRollAngle ||
          pitch > _maxPitchAngle) {
        _consecutiveValidFrames = 0;
        setState(() {
          _statusText = 'Vui lòng giữ mặt nhìn thẳng vào camera';
          _detailHint = 'Vui lòng giữ mặt thẳng và đúng vị trí';
        });
        _isProcessingFrame = false;
        return;
      }

      final double? leftEyeOpen = face.leftEyeOpenProbability;
      final double? rightEyeOpen = face.rightEyeOpenProbability;
      if ((leftEyeOpen != null && leftEyeOpen < _minEyeOpenProb) ||
          (rightEyeOpen != null && rightEyeOpen < _minEyeOpenProb)) {
        _consecutiveValidFrames = 0;
        setState(() {
          _statusText = 'Vui lòng mở mắt rõ ràng';
          _detailHint = 'Giữ ánh sáng đủ sáng và nhìn thẳng';
        });
        _isProcessingFrame = false;
        return;
      }

      _consecutiveValidFrames++;
      setState(() {
        _statusText = 'Giữ nguyên tư thế nhìn thẳng...';
        _detailHint =
        'Đã khớp ${min(_consecutiveValidFrames, _requiredValidFrames)}/$_requiredValidFrames khung hình chuẩn';
      });

      if (_consecutiveValidFrames >= _requiredValidFrames) {
        await _completeScan(face);
      }
    } catch (_) {
      // Bỏ qua frame lỗi tạm thời
    } finally {
      _isProcessingFrame = false;
    }
  }

  List<double>? _extractNormalizedFeatureVector(Face face) {
    final leftEye = face.landmarks[FaceLandmarkType.leftEye]?.position;
    final rightEye = face.landmarks[FaceLandmarkType.rightEye]?.position;
    final nose = face.landmarks[FaceLandmarkType.noseBase]?.position;
    final leftMouth = face.landmarks[FaceLandmarkType.leftMouth]?.position;
    final rightMouth = face.landmarks[FaceLandmarkType.rightMouth]?.position;

    if (leftEye == null ||
        rightEye == null ||
        nose == null ||
        leftMouth == null ||
        rightMouth == null) {
      return null;
    }

    double dist(Point<int> p1, Point<int> p2) =>
        sqrt(pow(p1.x - p2.x, 2) + pow(p1.y - p2.y, 2));

    final double eyeDist = dist(leftEye, rightEye);
    if (eyeDist < 1.0) return null;

    final double boxRatio = face.boundingBox.height > 0
        ? face.boundingBox.width / face.boundingBox.height
        : 0.75;

    return [
      dist(leftEye, nose) / eyeDist,
      dist(rightEye, nose) / eyeDist,
      dist(nose, leftMouth) / eyeDist,
      dist(nose, rightMouth) / eyeDist,
      dist(leftMouth, rightMouth) / eyeDist,
      dist(leftEye, leftMouth) / eyeDist,
      dist(rightEye, rightMouth) / eyeDist,
      boxRatio,
    ];
  }

  double _averageDiff(List<double> a, List<double> b) {
    final int len = min(a.length, b.length);
    if (len == 0) return 999.0;
    double sum = 0;
    for (int i = 0; i < len; i++) {
      sum += (a[i] - b[i]).abs();
    }
    return sum / len;
  }

  Future<void> _completeScan(Face face) async {
    if (_isCompleted) return;
    _isCompleted = true;

    try {
      await _cameraController?.stopImageStream();
    } catch (_) {}

    final featureVector = _extractNormalizedFeatureVector(face);
    if (featureVector == null) {
      _isCompleted = false;
      _consecutiveValidFrames = 0;
      if (mounted) {
        setState(() {
          _statusText = 'Chưa bắt đủ các điểm mốc trên khuôn mặt';
          _detailHint = 'Hãy nhìn thẳng và giữ ánh sáng rõ hơn';
        });
        try {
          await _cameraController?.startImageStream(_processCameraImage);
        } catch (_) {}
      }
      return;
    }

    final prefs = await SharedPreferences.getInstance();

    if (widget.isRegisterMode) {
      final profileData = jsonEncode({
        'account': widget.accountEmail.trim().toLowerCase(),
        'vector': featureVector,
        'updatedAt': DateTime.now().toIso8601String(),
      });
      await prefs.setString(_faceProfileKey, profileData);
      if (!mounted) return;
      Navigator.pop(context, true);
      return;
    }

    final savedRaw = prefs.getString(_faceProfileKey);
    if (savedRaw == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Tài khoản này chưa có mẫu khuôn mặt đã đăng ký.'),
        ),
      );
      Navigator.pop(context, false);
      return;
    }

    try {
      final savedMap = jsonDecode(savedRaw) as Map<String, dynamic>;
      final savedList = (savedMap['vector'] as List<dynamic>? ?? [])
          .map((e) => (e as num).toDouble())
          .toList();

      final double diff = _averageDiff(featureVector, savedList);
      if (diff > _maxAllowedAvgDiff) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Khuôn mặt chưa khớp tài khoản (${diff.toStringAsFixed(2)} > $_maxAllowedAvgDiff).',
            ),
          ),
        );
        Navigator.pop(context, false);
        return;
      }
    } catch (_) {
      if (!mounted) return;
      Navigator.pop(context, false);
      return;
    }

    if (!mounted) return;
    Navigator.pop(context, true);
  }

  InputImage? _buildInputImage(
      CameraImage image,
      CameraDescription description,
      ) {
    final rotation =
        InputImageRotationValue.fromRawValue(description.sensorOrientation) ??
            InputImageRotation.rotation270deg;
    final format = InputImageFormatValue.fromRawValue(image.format.raw) ??
        (defaultTargetPlatform == TargetPlatform.android
            ? InputImageFormat.nv21
            : InputImageFormat.bgra8888);

    if (image.planes.isEmpty) return null;

    final WriteBuffer allBytes = WriteBuffer();
    for (final Plane plane in image.planes) {
      allBytes.putUint8List(plane.bytes);
    }

    return InputImage.fromBytes(
      bytes: allBytes.done().buffer.asUint8List(),
      metadata: InputImageMetadata(
        size: Size(image.width.toDouble(), image.height.toDouble()),
        rotation: rotation,
        format: format,
        bytesPerRow: image.planes.first.bytesPerRow,
      ),
    );
  }

  @override
  void dispose() {
    _isCompleted = true;
    _cameraController?.dispose();
    _faceDetector.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const String heading = 'Xác thực khuôn mặt';

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFFDBEAFE),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.verified_user_outlined,
                      size: 16,
                      color: Color(0xFF1E3A8A),
                    ),
                    SizedBox(width: 6),
                    Text(
                      'Cài đặt bảo mật',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF1E3A8A),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Text(
                heading,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF1E293B),
                ),
              ),
              const SizedBox(height: 28),
              Container(
                width: _scanSize + 12,
                height: _scanSize + 12,
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: const Color(0xFF2B5B84),
                    width: 3,
                  ),
                ),
                child: SizedBox(
                  width: _scanSize,
                  height: _scanSize,
                  child: ClipOval(
                    child: (!_isInitializing &&
                        _cameraController != null &&
                        _cameraController!.value.isInitialized)
                        ? FittedBox(
                      fit: BoxFit.cover,
                      child: SizedBox(
                        width: _cameraController!
                            .value.previewSize?.height ??
                            _scanSize,
                        height: _cameraController!
                            .value.previewSize?.width ??
                            _scanSize,
                        child: CameraPreview(_cameraController!),
                      ),
                    )
                        : Container(
                      color: const Color(0xFFE2E8F0),
                      alignment: Alignment.center,
                      child: const CircularProgressIndicator(
                        color: Color(0xFF2B5B84),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 24),
              Text(
                _statusText,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF1E293B),
                ),
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const SizedBox(
                    width: 15,
                    height: 15,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Color(0xFF2B5B84),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      _detailHint,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 13,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 32),
              SizedBox(
                width: 180,
                height: 46,
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(context, false),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFE2E8F0),
                    foregroundColor: const Color(0xFF334155),
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(24),
                    ),
                  ),
                  child: const Text(
                    'Hủy',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}