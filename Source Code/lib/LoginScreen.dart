import 'dart:convert';

import 'package:demo/FaceScanScreen.dart';
import 'package:demo/HomeScreen.dart';
import 'package:demo/RegisterScreen.dart';
import 'package:flutter/material.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final TextEditingController _accountController = TextEditingController();
  final TextEditingController _passController = TextEditingController();
  final LocalAuthentication _auth = LocalAuthentication();

  bool _obscurePassword = true;
  String _errorMessage = '';

  String _prefixFor(String account) {
    final normalized = account.trim().toLowerCase();
    return 'acc_${base64Url.encode(utf8.encode(normalized))}';
  }

  void _goToHome(String name, String email) {
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (context) => HomeScreen(userName: name, userEmail: email),
      ),
    );
  }

  Future<void> _handlePasswordLogin() async {
    final inputAccount = _accountController.text.trim();
    final inputPass = _passController.text;

    if (inputAccount.isEmpty || inputPass.isEmpty) {
      setState(() {
        _errorMessage =
        'Vui lòng nhập đầy đủ Tên đăng nhập/Email và Mật khẩu.';
      });
      return;
    }

    final prefs = await SharedPreferences.getInstance();
    final prefix = _prefixFor(inputAccount);
    final savedPass = prefs.getString('${prefix}_pass');

    if (savedPass == null || savedPass != inputPass) {
      setState(() {
        _errorMessage = 'Tài khoản hoặc mật khẩu không chính xác.';
      });
      return;
    }

    await prefs.setString('last_account', inputAccount);
    final savedName = prefs.getString('${prefix}_name') ??
        (inputAccount.contains('@')
            ? inputAccount.split('@').first
            : inputAccount);

    if (!mounted) return;
    setState(() => _errorMessage = '');
    _goToHome(savedName, inputAccount);
  }

  Future<bool?> _showIndependentFingerprintDialog() {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xác thực vân tay'),
        content: const Text(
          'Mô phỏng quét vân tay trong ứng dụng để đăng nhập nhanh.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Giả lập chạm thành công'),
          ),
        ],
      ),
    );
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

  Future<void> _loginWithBiometric({required bool isFingerprint}) async {
    final prefs = await SharedPreferences.getInstance();
    final typedAccount = _accountController.text.trim();
    final targetAccount = typedAccount.isNotEmpty
        ? typedAccount
        : (prefs.getString('last_account') ?? '');
    final String typeName = isFingerprint ? 'vân tay' : 'khuôn mặt';

    if (targetAccount.isEmpty) {
      setState(() {
        _errorMessage = 'Tài khoản hoặc mật khẩu không chính xác.';
      });
      return;
    }

    final prefix = _prefixFor(targetAccount);
    final savedPass = prefs.getString('${prefix}_pass');
    if (savedPass == null) {
      setState(() {
        _errorMessage = 'Tài khoản chưa bật $typeName hoặc không chính xác.';
      });
      return;
    }

    final bool isEnabled = isFingerprint
        ? (prefs.getBool('${prefix}_fingerprint_enabled') ?? false)
        : (prefs.getBool('${prefix}_face_enabled') ?? false);

    if (!isEnabled) {
      setState(() {
        _errorMessage = 'Tài khoản chưa bật $typeName hoặc không chính xác.';
      });
      return;
    }

    final savedName = prefs.getString('${prefix}_name') ??
        (targetAccount.contains('@')
            ? targetAccount.split('@').first
            : targetAccount);

    if (!isFingerprint) {
      final bool? faceMatched = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (context) => FaceScanScreen(
            isRegisterMode: false,
            accountEmail: targetAccount,
          ),
        ),
      );
      if (!mounted) return;
      if (faceMatched == true) {
        await prefs.setString('last_account', targetAccount);
        if (!mounted) return;
        setState(() => _errorMessage = '');
        _goToHome(savedName, targetAccount);
      } else {
        setState(() {
          _errorMessage = 'Xác thực khuôn mặt không chính xác.';
        });
      }
      return;
    }

    if (await _isEmulatorWithoutBiometrics()) {
      if (!mounted) return;
      final bool simOk = (await _showIndependentFingerprintDialog()) ?? false;
      if (simOk && mounted) {
        await prefs.setString('last_account', targetAccount);
        if (!mounted) return;
        setState(() => _errorMessage = '');
        _goToHome(savedName, targetAccount);
      }
      return;
    }

    bool didAuthenticate = false;
    try {
      final bool isSupported = await _auth.isDeviceSupported();
      final bool canCheck = await _auth.canCheckBiometrics;
      final List<BiometricType> available = await _auth.getAvailableBiometrics();
      if (!isSupported || (!canCheck && available.isEmpty)) {
        setState(() {
          _errorMessage = 'Tài khoản chưa bật vân tay hoặc không chính xác.';
        });
        return;
      }

      didAuthenticate = await _auth.authenticate(
        localizedReason: 'Xác thực $typeName để đăng nhập vào AnTâm',
        biometricOnly: true,
        persistAcrossBackgrounding: true,
      );
    } on LocalAuthException {
      setState(() {
        _errorMessage = 'Xác thực vân tay không chính xác.';
      });
      return;
    } catch (_) {
      setState(() {
        _errorMessage = 'Xác thực vân tay không chính xác.';
      });
      return;
    }

    if (didAuthenticate && mounted) {
      await prefs.setString('last_account', targetAccount);
      if (!mounted) return;
      setState(() => _errorMessage = '');
      _goToHome(savedName, targetAccount);
    }
  }

  @override
  void dispose() {
    _accountController.dispose();
    _passController.dispose();
    super.dispose();
  }

  Widget _buildBiometricCard({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 20),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: const BoxDecoration(
                  color: Color(0xFFDBEAFE),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, color: const Color(0xFF1E3A8A), size: 28),
              ),
              const SizedBox(height: 10),
              Text(
                label,
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF334155),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
            child: Column(
              children: [
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: const Color(0xFFBFDBFE),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: const Icon(
                    Icons.verified_user_outlined,
                    size: 32,
                    color: Color(0xFF1E3A8A),
                  ),
                ),
                const SizedBox(height: 14),
                const Text(
                  'AnTâm',
                  style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF1E293B),
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Đăng nhập để tiếp tục',
                  style: TextStyle(fontSize: 14, color: Color(0xFF64748B)),
                ),
                const SizedBox(height: 28),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Tên đăng nhập hoặc Email',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF334155),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _accountController,
                  decoration: InputDecoration(
                    hintText: 'Nhập tên đăng nhập hoặc email',
                    prefixIcon:
                    const Icon(Icons.person_outline, color: Colors.grey),
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Mật khẩu',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF334155),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _passController,
                  obscureText: _obscurePassword,
                  decoration: InputDecoration(
                    hintText: 'Nhập mật khẩu',
                    prefixIcon:
                    const Icon(Icons.lock_outline, color: Colors.grey),
                    suffixIcon: IconButton(
                      icon: Icon(
                        _obscurePassword
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                        color: Colors.grey,
                      ),
                      onPressed: () {
                        setState(() => _obscurePassword = !_obscurePassword);
                      },
                    ),
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                    ),
                  ),
                ),
                const SizedBox(height: 22),
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: ElevatedButton(
                    onPressed: _handlePasswordLogin,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF2B5B84),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(26),
                      ),
                    ),
                    child: const Text(
                      'Đăng nhập',
                      style:
                      TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                const Text(
                  'ĐĂNG NHẬP NHANH',
                  style: TextStyle(
                    fontSize: 12,
                    letterSpacing: 1.1,
                    color: Color(0xFF64748B),
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    _buildBiometricCard(
                      icon: Icons.fingerprint,
                      label: 'Vân tay',
                      onTap: () => _loginWithBiometric(isFingerprint: true),
                    ),
                    const SizedBox(width: 14),
                    _buildBiometricCard(
                      icon: Icons.face_retouching_natural,
                      label: 'Khuôn mặt',
                      onTap: () => _loginWithBiometric(isFingerprint: false),
                    ),
                  ],
                ),
                const SizedBox(height: 22),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Text(
                      'Chưa có tài khoản? ',
                      style: TextStyle(color: Color(0xFF64748B)),
                    ),
                    GestureDetector(
                      onTap: () async {
                        final registeredEmail = await Navigator.push<String>(
                          context,
                          MaterialPageRoute(
                            builder: (context) => const RegisterScreen(),
                          ),
                        );
                        if (!mounted) return;
                        if (registeredEmail != null &&
                            registeredEmail.isNotEmpty) {
                          _accountController.clear();
                          _passController.clear();
                          setState(() => _errorMessage = '');
                        }
                      },
                      child: const Text(
                        'Đăng ký ngay',
                        style: TextStyle(
                          color: Color(0xFF2B5B84),
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
                if (_errorMessage.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.red.shade50,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.red.shade200),
                    ),
                    child: Text(
                      _errorMessage,
                      style: TextStyle(color: Colors.red.shade800, fontSize: 13),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}