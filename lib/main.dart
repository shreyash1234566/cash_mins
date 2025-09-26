import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:open_file/open_file.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'dart:async';  // Added for Timer
import 'dart:io';     // Added for Platform and File
import 'dart:convert'; // Added for base64Decode

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: SplashScreen(),
    );
  }
}

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  @override
  void initState() {
    super.initState();
    Timer(const Duration(seconds: 2), () {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (context) => const WebViewScreen()),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: Colors.white,
      body: Center(
        child: Image(
          image: AssetImage('assets/icon/png.png'), // Ensure this path is correct
          width: 150,
        ),
      ),
    );
  }
}

class WebViewScreen extends StatefulWidget {
  const WebViewScreen({super.key});

  @override
  State<WebViewScreen> createState() => _WebViewScreenState();
}

class _WebViewScreenState extends State<WebViewScreen> {
  late final WebViewController _controller;
  var _isLoading = true;

  @override
  void initState() {
    super.initState();
    _requestStoragePermission();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel('BlobChannel', onMessageReceived: (message) {
        _saveBase64File(message.message);
      })
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (String url) {
            setState(() {
              _isLoading = false;
            });
          },
          onNavigationRequest: (request) {
            final url = request.url.toLowerCase();
            debugPrint("Navigating to: $url");

            if (url.endsWith(".pdf") || url.contains("download")) {
              _openInWebView(url);
              return NavigationDecision.prevent;
            }

            if (url.startsWith("blob:")) {
              _convertBlobToBase64(url);
              return NavigationDecision.prevent;
            }

            return NavigationDecision.navigate;
          },
        ),
      )
      ..loadRequest(Uri.parse("https://account-the-jodhpur-mine.vercel.app/"));
  }

  Future<void> _requestStoragePermission() async {
    if (!Platform.isAndroid) return;

    final info = await DeviceInfoPlugin().androidInfo;
    final sdkInt = info.version.sdkInt;

    PermissionStatus status;
    // For modern Android (SDK 30+), Scoped Storage is enforced.
    // We only need to ask for permission for older versions.
    if (sdkInt < 30) {
      status = await Permission.storage.request();
      if (!status.isGranted) {
        _showPermissionDeniedMessage();
      }
    }
  }

  void _showPermissionDeniedMessage() {
    // We don't use 'mounted' here because this can be called from initState.
    // A simple way is to show it after a short delay to ensure context is ready.
    Future.delayed(const Duration(milliseconds: 100), () {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Storage permission is required for downloads on older Android.")),
        );
      }
    });
  }

  void _openInWebView(String url) async {
    await _controller.runJavaScript('window.open("$url", "_blank");');
  }

  void _convertBlobToBase64(String blobUrl) async {
    await _controller.runJavaScript('''
      (async () => {
        try {
          const response = await fetch("$blobUrl");
          const blob = await response.blob();
          const reader = new FileReader();
          reader.onloadend = () => {
            BlobChannel.postMessage(reader.result);
          };
          reader.readAsDataURL(blob);
        } catch (e) {
          console.error("Error reading blob: " + e);
        }
      })();
    ''');
  }

  Future<void> _saveBase64File(String dataUrl) async {
    // FIX: Capture the ScaffoldMessenger before any async operations.
    final scaffoldMessenger = ScaffoldMessenger.of(context);

    try {
      final base64Str = dataUrl.split(',').last;
      final bytes = base64Decode(base64Str);

      // FIX: Use getApplicationDocumentsDirectory, which is the modern, reliable way.
      // It saves to a location private to your app.
      final directory = await getApplicationDocumentsDirectory();

      final filePath = '${directory.path}/tjmtpl_${DateTime.now().millisecondsSinceEpoch}.pdf';
      final file = File(filePath);
      await file.writeAsBytes(bytes);

      scaffoldMessenger.showSnackBar(
        SnackBar(content: Text("Downloaded to: ${file.path}")),
      );

      await OpenFile.open(file.path);
    } catch (e) {
      scaffoldMessenger.showSnackBar(
        SnackBar(content: Text("Download failed: $e")),
      );
    }
  }

  Future<bool> _handleBackPressed() async {
    if (await _controller.canGoBack()) {
      _controller.goBack();
      return false; // Prevent app from closing
    }
    return true; // Allow app to close
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvoked: (didPop) async {
        if (didPop) {
          return;
        }
        final bool canPop = await _handleBackPressed();
        if (canPop && mounted) {
          Navigator.pop(context);
        }
      },
      child: Scaffold(
        body: SafeArea(
          child: Stack(
            children: [
              WebViewWidget(controller: _controller),
              if (_isLoading)
                const Center(
                  child: CircularProgressIndicator(),
                ),
            ],
          ),
        ),
      ),
    );
  }
}