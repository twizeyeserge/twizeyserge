import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

const store = FlutterSecureStorage();
const gold = Color(0xFFE0B44C), up = Color(0xFF3DBE8B), down = Color(0xFFE5636B);

void main() => runApp(MaterialApp(
    title: 'HFM Smart Scalper AI',
    theme: ThemeData(
        brightness: Brightness.dark,
        colorSchemeSeed: gold,
        scaffoldBackgroundColor: const Color(0xFF101826)),
    home: const Home()));

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  String url = '', token = '', error = '';
  Map? data;
  Timer? timer;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    () async {
      url = await store.read(key: 'url') ?? '';
      token = await store.read(key: 'token') ?? '';
      timer = Timer.periodic(const Duration(seconds: 3), (_) => refresh());
      refresh();
    }();
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<Map> call(String method, String path, [Map? body]) async {
    if (!url.startsWith('https://')) throw 'Tap CONNECT MT5 and enter an https address';
    final req = http.Request(method, Uri.parse('$url$path'))
      ..followRedirects = false
      ..headers.addAll({'X-Token': token, 'Content-Type': 'application/json'});
    if (body != null) req.body = jsonEncode(body);
    final res = await http.Response.fromStream(
        await req.send().timeout(const Duration(seconds: 8)));
    final json = jsonDecode(res.body) as Map;
    if (res.statusCode != 200) throw '${json['detail']}';
    return json;
  }

  Future<void> refresh() async {
    if (busy) return;
    busy = true;
    try {
      data = await call('GET', '/api/status');
      error = '';
    } catch (e) {
      data = null; // never show stale numbers as current
      error = '$e';
    }
    busy = false;
    if (mounted) setState(() {});
  }

  Future<void> command(String action, [String confirm = '']) async {
    try {
      await call('POST', '/api/command', {'action': action, 'confirm': confirm});
      await refresh();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<List<String>?> form(String title, Map<String, String> fields, {bool hide = false}) {
    final c = {for (final e in fields.entries) e.key: TextEditingController(text: e.value)};
    return showDialog<List<String>>(
        context: context,
        builder: (ctx) => AlertDialog(
              title: Text(title),
              content: SingleChildScrollView(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                for (final k in c.keys)
                  TextField(
                      controller: c[k],
                      obscureText: hide && k == 'API token',
                      decoration: InputDecoration(labelText: k))
              ])),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
                FilledButton(
                    onPressed: () => Navigator.pop(ctx, [for (final x in c.values) x.text.trim()]),
                    child: const Text('Confirm'))
              ],
            ));
  }

  Future<void> connect() async {
    final v = await form('Connect to your MT5 server', {'Server address': url, 'API token': token}, hide: true);
    if (v == null) return;
    url = v[0].replaceAll(RegExp(r'/+$'), '');
    token = v[1];
    await store.write(key: 'url', value: url);
    await store.write(key: 'token', value: token);
    refresh();
  }

  Future<void> start() async {
    if (data?['ea']?['mode'] == 'DEMO') return command('start');
    final v = await form('Real money. Type LIVE to start', {'Confirmation': ''});
    if (v != null) command('start', v[0]);
  }

  Future<void> editSettings() async {
    final s = Map<String, dynamic>.from(data!['settings']);
    const names = {
      'risk': 'Risk % per trade', 'sl': 'Stop Loss (pips)', 'tp': 'Take Profit (pips)',
      'daily_loss': 'Max daily loss %', 'drawdown': 'Max drawdown %', 'max_trades': 'Max trades per day',
      'start': 'Session start (UTC hour)', 'end': 'Session end (UTC hour)', 'spread': 'Max spread (pips)'
    };
    final v = await form('Settings', {for (final k in names.keys) names[k]!: '${s[k]}'});
    if (v == null) return;
    try {
      var i = 0;
      await call('PUT', '/api/settings', {for (final k in names.keys) k: num.parse(v[i++])});
      await refresh();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Widget button(String label, Color color, VoidCallback? tap) => Padding(
      padding: const EdgeInsets.only(top: 10),
      child: FilledButton(
          style: FilledButton.styleFrom(
              backgroundColor: color, foregroundColor: Colors.black, minimumSize: const Size.fromHeight(56)),
          onPressed: tap,
          child: Text(label, style: const TextStyle(fontWeight: FontWeight.bold))));

  @override
  Widget build(BuildContext context) {
    final Map ea = data?['ea'] ?? {};
    final online = data?['online'] == true;
    String n(String k, [int d = 2]) => online && ea[k] != null ? (ea[k] as num).toStringAsFixed(d) : '--';
    Widget row(String a, String b) => ListTile(dense: true, title: Text(a), trailing: Text(b, style: const TextStyle(fontSize: 18)));
    return Scaffold(
      appBar: AppBar(title: const Text('HFM Smart Scalper AI'), actions: [
        IconButton(onPressed: data == null ? null : editSettings, icon: const Icon(Icons.tune))
      ]),
      body: SafeArea(
          child: ListView(padding: const EdgeInsets.all(16), children: [
        Text(online ? '${ea['mode']} account, MT5 online' : 'MT5 not connected',
            style: TextStyle(fontSize: 22, color: !online ? down : ea['mode'] == 'DEMO' ? up : gold)),
        Text(online ? 'Auto trading ${data!['run'] ? 'ON' : 'OFF'}: ${ea['note']}' : error),
        row('Balance', n('balance')),
        row('Equity', n('equity')),
        row('Free margin', n('margin')),
        row('Today P/L', n('daily')),
        row('EURUSD bid', n('price', 5)),
        if (online) SizedBox(height: 220, child: CustomPaint(painter: Candles(ea['candles'] ?? []))),
        button('CONNECT MT5', gold, connect),
        button('START AUTO TRADING', up, online && data!['run'] != true ? start : null),
        button('STOP TRADING', Colors.blueGrey.shade200, () => command('stop')),
        button('EMERGENCY STOP', down, () => command('emergency')),
        if (data?['estop'] == true) TextButton(onPressed: () => command('reset'), child: const Text('Reset emergency stop')),
        for (final s in [('Active trades', 'positions'), ('Trading history, 7 days', 'history')]) ...[
          Padding(padding: const EdgeInsets.only(top: 20), child: Text(s.$1, style: const TextStyle(fontSize: 18))),
          if (!online || (ea[s.$2] as List? ?? []).isEmpty) const Text('Nothing to show'),
          if (online)
            for (final line in ea[s.$2] ?? []) Text('$line'),
        ]
      ])),
    );
  }
}

class Candles extends CustomPainter {
  Candles(this.bars);
  final List bars;
  @override
  void paint(Canvas canvas, Size size) {
    if (bars.isEmpty) return;
    final hi = bars.map((b) => (b[1] as num).toDouble()).reduce(max);
    final lo = bars.map((b) => (b[2] as num).toDouble()).reduce(min);
    double y(num v) => hi == lo ? size.height / 2 : (hi - v) / (hi - lo) * size.height;
    final w = size.width / bars.length;
    for (var i = 0; i < bars.length; i++) {
      final b = bars[i], x = i * w + w / 2;
      final p = Paint()..color = b[3] >= b[0] ? up : down;
      canvas.drawLine(Offset(x, y(b[1])), Offset(x, y(b[2])), p);
      canvas.drawRect(Rect.fromLTRB(x - w * .35, y(max<num>(b[0], b[3])), x + w * .35, y(min<num>(b[0], b[3])) + 1), p);
    }
  }

  @override
  bool shouldRepaint(Candles old) => true;
}
