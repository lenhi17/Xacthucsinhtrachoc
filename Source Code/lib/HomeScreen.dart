import 'dart:convert';

import 'package:demo/FaceScanScreen.dart';
import 'package:demo/LoginScreen.dart';
import 'package:flutter/material.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

class HomeScreen extends StatefulWidget {
  final String userName;
  final String userEmail;

  const HomeScreen({
    super.key,
    required this.userName,
    required this.userEmail,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final LocalAuthentication _auth = LocalAuthentication();
  bool _isFingerprintEnabled = false;
  bool _isFaceEnabled = false;

  String get _accountPrefix {
    final normalized = widget.userEmail.trim().toLowerCase();
    return 'acc_${base64Url.encode(utf8.encode(normalized))}';
  }

  @override
  void initState() {
    super.initState();
    _loadStatus();
  }

  Future<void> _loadStatus() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('last_account', widget.userEmail.trim());
    if (!mounted) return;
    setState(() {
      _isFingerprintEnabled =
          prefs.getBool('${_accountPrefix}_fingerprint_enabled') ?? false;
      _isFaceEnabled =
          prefs.getBool('${_accountPrefix}_face_enabled') ?? false;
    });
  }

  Future<bool> _verifyRealFingerprint({required String reason}) async {
    try {
      final bool isSupported = await _auth.isDeviceSupported();
      final bool canCheck = await _auth.canCheckBiometrics;
      final List<BiometricType> available = await _auth.getAvailableBiometrics();

      if (!isSupported || (!canCheck && available.isEmpty)) {
        if (!mounted) return false;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Thiết bị chưa hỗ trợ hoặc chưa cài vân tay trong Cài đặt máy.',
            ),
          ),
        );
        return false;
      }

      return await _auth.authenticate(
        localizedReason: reason,
        biometricOnly: true,
        persistAcrossBackgrounding: true,
      );
    } on LocalAuthException {
      if (!mounted) return false;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Xác thực vân tay chưa thành công. Hãy đặt và giữ ngón tay trên cảm biến.',
          ),
        ),
      );
      return false;
    } catch (_) {
      if (!mounted) return false;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Không thể gọi xác thực vân tay hệ thống.'),
        ),
      );
      return false;
    }
  }

  Future<bool> _isEmulatorWithoutBiometrics() async {
    try {
      final bool isSupported = await _auth.isDeviceSupported();
      final bool canCheck = await _auth.canCheckBiometrics;
      final List<BiometricType> available = await _auth.getAvailableBiometrics();
      return !isSupported && !canCheck && available.isEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _verifyFingerprint({
    required String title,
    required String reason,
  }) async {
    if (await _isEmulatorWithoutBiometrics()) {
      if (!mounted) return false;
      return _showStandaloneFingerprintDialog(title: title);
    }
    return _verifyRealFingerprint(reason: reason);
  }

  Future<bool> _showStandaloneFingerprintDialog({required String title}) async {
    final result = await showModalBottomSheet<bool>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF1E293B),
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Chế độ vân tay độc lập trong app khi kiểm thử môi trường máy ảo',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: Color(0xFF64748B)),
              ),
              const SizedBox(height: 24),
              InkWell(
                onTap: () => Navigator.pop(ctx, true),
                borderRadius: BorderRadius.circular(100),
                child: Container(
                  padding: const EdgeInsets.all(20),
                  decoration: const BoxDecoration(
                    color: Color(0xFFDBEAFE),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.fingerprint,
                    size: 56,
                    color: Color(0xFF1E3A8A),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Chạm vào biểu tượng vân tay để xác nhận',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF1E3A8A),
                ),
              ),
              const SizedBox(height: 16),
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Hủy'),
              ),
            ],
          ),
        );
      },
    );
    return result ?? false;
  }

  Future<void> _toggleBiometric({
    required bool value,
    required bool isFingerprint,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final key = isFingerprint
        ? '${_accountPrefix}_fingerprint_enabled'
        : '${_accountPrefix}_face_enabled';
    final label = isFingerprint ? 'Vân tay' : 'Khuôn mặt';

    if (!value) {
      if (!isFingerprint) {
        final bool? confirmFace = await Navigator.push<bool>(
          context,
          MaterialPageRoute(
            builder: (context) => FaceScanScreen(
              isRegisterMode: false,
              accountEmail: widget.userEmail,
            ),
          ),
        );
        if (!mounted) return;
        if (confirmFace != true) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Cần xác nhận khuôn mặt thành công để tắt tính năng này.',
              ),
            ),
          );
          return;
        }
      } else {
        final bool confirmFingerprint = await _verifyFingerprint(
          title: 'Xác nhận tắt Vân tay',
          reason: 'Xác nhận Vân tay để tắt đăng nhập nhanh',
        );
        if (!mounted) return;
        if (!confirmFingerprint) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Cần xác nhận vân tay thành công để tắt tính năng này.',
              ),
            ),
          );
          return;
        }
      }

      await prefs.setBool(key, false);
      if (!mounted) return;
      setState(() {
        if (isFingerprint) {
          _isFingerprintEnabled = false;
        } else {
          _isFaceEnabled = false;
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Đã tắt đăng nhập nhanh bằng $label.')),
      );
      return;
    }

    if (!isFingerprint) {
      final bool? faceOk = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (context) => FaceScanScreen(
            isRegisterMode: true,
            accountEmail: widget.userEmail,
          ),
        ),
      );
      if (!mounted) return;
      if (faceOk == true) {
        await prefs.setBool(key, true);
        if (!mounted) return;
        setState(() => _isFaceEnabled = true);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Đã bật đăng nhập nhanh bằng Khuôn mặt!'),
            backgroundColor: Colors.green,
          ),
        );
      }
      return;
    }

    final bool ok = await _verifyFingerprint(
      title: 'Xác nhận bật Vân tay',
      reason: 'Xác nhận Vân tay để bật đăng nhập nhanh',
    );

    if (!mounted) return;
    if (ok) {
      await prefs.setBool(key, true);
      if (!mounted) return;
      setState(() => _isFingerprintEnabled = true);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Đã bật đăng nhập nhanh bằng $label!'),
          backgroundColor: Colors.green,
        ),
      );
    }
  }

  String _getInitials(String name) {
    final parts = name.trim().split(' ');
    if (parts.length >= 2) {
      return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
    }
    return name.isNotEmpty ? name[0].toUpperCase() : 'U';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: const Color(0xFFF8FAFC),
        elevation: 0,
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: const Color(0xFFBFDBFE),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(
                Icons.verified_user_outlined,
                color: Color(0xFF1E3A8A),
                size: 20,
              ),
            ),
            const SizedBox(width: 10),
            const Text(
              'AnTâm',
              style: TextStyle(
                color: Color(0xFF1E293B),
                fontWeight: FontWeight.bold,
                fontSize: 20,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            onPressed: () {
              Navigator.pushReplacement(
                context,
                MaterialPageRoute(builder: (context) => const LoginScreen()),
              );
            },
            icon: const Icon(Icons.logout, color: Color(0xFF334155)),
            tooltip: 'Đăng xuất',
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 28,
                    backgroundColor: const Color(0xFF2B5B84),
                    child: Text(
                      _getInitials(widget.userName),
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 18,
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Xin chào, ${widget.userName}',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF1E293B),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          widget.userEmail,
                          style: const TextStyle(
                            fontSize: 13,
                            color: Color(0xFF64748B),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFDBEAFE),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.verified_user_outlined,
                                size: 14,
                                color: Color(0xFF1E3A8A),
                              ),
                              SizedBox(width: 4),
                              Text(
                                'Tài khoản đang được bảo vệ',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF1E3A8A),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Cài đặt bảo mật',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF1E293B),
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Bật đăng nhập nhanh bằng sinh trắc học cho thiết bị này',
                    style: TextStyle(fontSize: 13, color: Color(0xFF64748B)),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: const BoxDecoration(
                          color: Color(0xFFDBEAFE),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.fingerprint,
                          color: Color(0xFF1E3A8A),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Vân tay',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                                color: Color(0xFF1E293B),
                              ),
                            ),
                            Text(
                              _isFingerprintEnabled ? 'Đang bật' : 'Chưa bật',
                              style: TextStyle(
                                fontSize: 13,
                                color: _isFingerprintEnabled
                                    ? const Color(0xFF2B5B84)
                                    : const Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Switch(
                        value: _isFingerprintEnabled,
                        activeThumbColor: Colors.white,
                        activeTrackColor: const Color(0xFF2B5B84),
                        onChanged: (val) => _toggleBiometric(
                          value: val,
                          isFingerprint: true,
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 28, color: Color(0xFFE2E8F0)),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: const BoxDecoration(
                          color: Color(0xFFDBEAFE),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.face_retouching_natural,
                          color: Color(0xFF1E3A8A),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Khuôn mặt',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                                color: Color(0xFF1E293B),
                              ),
                            ),
                            Text(
                              _isFaceEnabled ? 'Đang bật' : 'Chưa bật',
                              style: TextStyle(
                                fontSize: 13,
                                color: _isFaceEnabled
                                    ? const Color(0xFF2B5B84)
                                    : const Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Switch(
                        value: _isFaceEnabled,
                        activeThumbColor: Colors.white,
                        activeTrackColor: const Color(0xFF2B5B84),
                        onChanged: (val) => _toggleBiometric(
                          value: val,
                          isFingerprint: false,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}