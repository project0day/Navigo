/// Ways to support the project.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:qr/qr.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/strings.dart';
import '../places/place_text.dart';
import 'page_parts.dart';
import 'widgets.dart';

const kKofi = 'https://ko-fi.com/project0day';

class Coin {
  const Coin(this.name, this.sign, this.tint, this.address, this.link,
      {this.comment});
  final String name, sign, address;
  final Color tint;

  /// Opens a wallet with everything filled in.
  final String link;

  /// Without it the money does not arrive.
  final String? comment;
}

const kCoins = [
  Coin(
    'Bitcoin',
    'BTC',
    Color(0xFFF7931A),
    'bc1qlp2l088jrcj9k970ngrdst2y6ep7st3pqydnt7',
    'bitcoin:bc1qlp2l088jrcj9k970ngrdst2y6ep7st3pqydnt7',
  ),
  Coin(
    'Ethereum',
    'ETH',
    Color(0xFF627EEA),
    '0xfFf9ADb3C3043B1ACdbA7A03390d3d290466698f',
    'ethereum:0xfFf9ADb3C3043B1ACdbA7A03390d3d290466698f',
  ),
  Coin(
    'Gram',
    'TON',
    Color(0xFF0098EA),
    'UQAvfvh141q7M2ZmPE6YCmTFQW6pdoUXVTGrM2YBpt4iqOBF',
    'ton://transfer/UQAvfvh141q7M2ZmPE6YCmTFQW6pdoUXVTGrM2YBpt4iqOBF'
        '?text=126120282',
    comment: '126120282',
  ),
];

Future<void> openDonate(BuildContext context) =>
    openLuxPage(context, const DonatePage());

class DonatePage extends StatefulWidget {
  const DonatePage({super.key});

  @override
  State<DonatePage> createState() => _DonatePageState();
}

class _DonatePageState extends State<DonatePage> {
  Coin? _open;

  void _tell(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(text),
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 2),
    ));

  Future<void> _copy(String text, String told) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    HapticFeedback.selectionClick();
    _tell(told);
  }

  Future<void> _launch(String url, String failed) async {
    var ok = false;
    try {
      ok = await launchUrl(Uri.parse(url),
          mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (!ok && mounted) _tell(failed);
  }

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return Scaffold(
      backgroundColor: t.background,
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: EdgeInsets.fromLTRB(
              16, 8, 16, 32 + MediaQuery.paddingOf(context).bottom),
          children: [
            LuxPageHeader(title: pt('donate'), subtitle: pt('donateLead')),
            Material(
              color: const Color(0xFFFF5E5B),
              borderRadius: BorderRadius.circular(20),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => _launch(kKofi, S.of('checkNet')),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 18, 14, 18),
                  child: Row(
                    children: [
                      const Icon(Symbols.local_cafe_rounded,
                          size: 34, color: Colors.white, fill: 1),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              pt('donateCoffee'),
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              pt('donateKofi'),
                              style: const TextStyle(
                                  fontSize: 13.5, color: Colors.white),
                            ),
                          ],
                        ),
                      ),
                      const Icon(Symbols.open_in_new_rounded,
                          size: 21, color: Colors.white),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 26),
            LuxSection(pt('donateCrypto')),
            for (final c in kCoins) ...[
              _card(c),
              const SizedBox(height: 10),
            ],
            const SizedBox(height: 14),
            LuxNote(Symbols.favorite_rounded, pt('donateNote')),
          ],
        ),
      ),
    );
  }

  Widget _card(Coin c) {
    final t = luxThemeOf(context);
    final open = _open == c;
    return LuxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => setState(() => _open = open ? null : c),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    alignment: Alignment.center,
                    decoration:
                        BoxDecoration(color: c.tint, shape: BoxShape.circle),
                    child: Text(
                      c.sign,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          c.name,
                          style: TextStyle(
                            fontSize: 16.5,
                            fontWeight: FontWeight.w700,
                            color: t.onBackground,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          '${c.address.substring(0, 8)}…'
                          '${c.address.substring(c.address.length - 6)}',
                          style: TextStyle(fontSize: 13, color: t.textMuted),
                        ),
                      ],
                    ),
                  ),
                  AnimatedRotation(
                    turns: open ? 0.5 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: Icon(Symbols.expand_more_rounded,
                        color: t.textMuted),
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: open
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(16, 2, 16, 16),
                    child: _details(c),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }

  Widget _details(Coin c) {
    final t = luxThemeOf(context);
    final comment = c.comment;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Semantics(
              label: 'QR ${c.name}',
              child: CustomPaint(
                size: const Size.square(176),
                painter: _QrPainter(comment == null ? c.address : c.link),
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        SelectableText(
          c.address,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 14,
            height: 1.45,
            fontWeight: FontWeight.w600,
            color: t.onBackground,
          ),
        ),
        const SizedBox(height: 12),
        if (comment != null) ...[
          Material(
            color: const Color(0xFFE07B00).withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(14),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => _copy(comment, pt('donateCommentCopied')),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 11, 12, 11),
                child: Row(
                  children: [
                    const Icon(Symbols.warning_rounded,
                        size: 22, color: Color(0xFFE07B00), fill: 1),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            pt('donateComment', {'n': comment}),
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: t.onBackground,
                            ),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            pt('donateMust'),
                            style:
                                TextStyle(fontSize: 12.5, color: t.textMuted),
                          ),
                        ],
                      ),
                    ),
                    Icon(Symbols.content_copy_rounded,
                        size: 20, color: t.textMuted),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: t.primary,
            foregroundColor: t.onPrimary,
            minimumSize: const Size.fromHeight(50),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(15)),
          ),
          onPressed: () =>
              _copy(c.address, pt('donateCopied', {'c': c.name})),
          icon: const Icon(Symbols.content_copy_rounded, size: 20),
          label: Text(pt('donateCopy')),
        ),
        TextButton.icon(
          onPressed: () => _launch(c.link, pt('donateNoWallet')),
          icon: const Icon(Symbols.account_balance_wallet_rounded, size: 20),
          label: Text(pt('donateWallet')),
        ),
      ],
    );
  }
}

class _QrPainter extends CustomPainter {
  _QrPainter(this.data);
  final String data;
  late final QrImage _code = QrImage(QrCode(payload: QrPayload.fromString(data)));

  @override
  void paint(Canvas canvas, Size size) {
    final n = _code.moduleCount, d = size.width / n;
    final path = Path();
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        if (_code.isDark(y, x)) {
          // A hair of overlap hides the seams.
          path.addRect(Rect.fromLTWH(x * d, y * d, d + 0.2, d + 0.2));
        }
      }
    }
    canvas.drawPath(path, Paint()..color = const Color(0xFF14181F));
  }

  @override
  bool shouldRepaint(_QrPainter old) => old.data != data;
}
