import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:zcanopy/utils/theme_extensions.dart';

class TermsOfServicePage extends StatefulWidget {
  const TermsOfServicePage({super.key});

  static const String termsUrl = 'https://www.zcanopy.com/terms';

  @override
  State<TermsOfServicePage> createState() => _TermsOfServicePageState();
}

class _TermsOfServicePageState extends State<TermsOfServicePage> {
  late final WebViewController _controller;
  int _progress = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.disabled)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (value) {
            if (mounted) setState(() => _progress = value);
          },
          onPageFinished: (_) {
            if (mounted) setState(() => _progress = 100);
          },
          onWebResourceError: (e) {
            if (e.isForMainFrame == true && mounted) {
              setState(() => _error = e.description);
            }
          },
        ),
      )
      ..loadRequest(Uri.parse(TermsOfServicePage.termsUrl));
  }

  Future<void> _openInBrowser() async {
    final uri = Uri.parse(TermsOfServicePage.termsUrl);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.appSurface,
      appBar: AppBar(
        backgroundColor: context.appSurface,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_ios_new, color: context.appPrimaryBrown),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'Terms of Agreement',
          style: TextStyle(
            color: context.appPrimaryBrown,
            fontWeight: FontWeight.w600,
          ),
        ),
        centerTitle: true,
        actions: [
          IconButton(
            tooltip: 'Open in browser',
            icon: Icon(Icons.open_in_new, color: context.appPrimaryBrown),
            onPressed: _openInBrowser,
          ),
        ],
      ),
      body: _error != null
          ? _buildFallback(context, isDark: Theme.of(context).brightness == Brightness.dark)
          : Stack(
              children: [
                WebViewWidget(controller: _controller),
                if (_progress < 100)
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: LinearProgressIndicator(
                      value: _progress / 100,
                      minHeight: 3,
                      backgroundColor: Colors.transparent,
                      color: context.appPrimaryBrown,
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _buildFallback(BuildContext context, {required bool isDark}) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.cloud_off,
            size: 48,
            color: isDark ? Colors.grey.shade500 : Colors.brown,
          ),
          const SizedBox(height: 16),
          Text(
            'Could not load the Terms of Agreement. Check your connection and try again.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              height: 1.5,
              color: context.appOnSurface,
            ),
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: context.appPrimaryBrown,
            ),
            onPressed: () {
              setState(() {
                _error = null;
                _progress = 0;
              });
              _controller.reload();
            },
            icon: const Icon(Icons.refresh, size: 18),
            label: const Text('Retry'),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: _openInBrowser,
            child: const Text('Open zcanopy.com/terms in browser'),
          ),
        ],
      ),
    );
  }
}
