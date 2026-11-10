import 'dart:html';
import 'dart:async';
import 'package:flutter/material.dart';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_tts/flutter_tts.dart';
import 'package:intl/intl.dart';
import 'mock_google_pay.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Payment Suno',
      theme: ThemeData(primarySwatch: Colors.blue),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final MockGooglePayService _gpay = MockGooglePayService();
  bool _enabled = false;
  StreamSubscription<List<Transaction>>? _sub;
  String _lastMatched = 'None';
  List<Transaction> _history = [];

  static const _prefsKey = 'tx_history_v1';

  @override
  void initState() {
    super.initState();
    _loadHistory();
    _startRealtime();
  }

  Timer? _pollTimer;
  // for SSE
  dynamic _sse; // avoid web-only import issues
  late final FlutterTts _tts;

  Future<void> _initTts() async {
    _tts = FlutterTts();
    try {
      await _tts.setLanguage('hi-IN');
    } catch (_) {
      // ignore if language not supported
    }
    await _tts.setSpeechRate(0.9);
  }

  void _startRealtime() {
    _initTts();
    if (kIsWeb) {
      // use EventSource via JS on web
      try {
        // ignore: undefined_prefixed_name
        _sse = EventSource('http://localhost:8080/api/stream');
        _sse.onmessage = (e) {
          try {
            final Map<String, dynamic> data = Map<String, dynamic>.from(jsonDecode(e.data as String)['payload']);
            // server payload contains total, payerName, createdAt
            final payer = data['payerName'] ?? 'Unknown';
            final total = (data['total'] is num) ? (data['total'] as num).toDouble() : double.tryParse('${data['total']}') ?? 0.0;
            DateTime createdAt;
            try {
              createdAt = DateTime.parse(data['createdAt']);
            } catch (_) {
              createdAt = DateTime.now();
            }

            // speak the transaction
            _speakServerTransaction(payer, total, createdAt);

            // insert a lightweight Transaction into history for UI
            final tx = Transaction(id: data['_id']?.toString() ?? DateTime.now().millisecondsSinceEpoch.toString(), amount: total, timestamp: createdAt);
            setState(() {
              _history.insert(0, tx);
              if (_history.length > 200) _history = _history.sublist(0, 200);
            });
            _saveHistory();
          } catch (err) {
            // ignore
          }
        };
      } catch (err) {
        // fallback to polling
      }
    }

    // polling fallback for non-web or if SSE not available
    _pollTimer = Timer.periodic(const Duration(seconds: 2), (_) async {
  try {
  final last = _history.isNotEmpty ? _history.first.createdAt.toIso8601String() : null;
  // Allow overriding the backend host at build/run-time via --dart-define=BASE_URL
  const dartDefined = String.fromEnvironment('BASE_URL', defaultValue: '');
  final defaultHost = kIsWeb ? 'http://localhost:8081' : 'http://10.0.2.2:8081';
  final host = dartDefined.isNotEmpty ? dartDefined : defaultHost;
  final uri = Uri.parse('$host/api/transactions' + (last != null ? '?from=$last' : ''));
        final resp = await http.get(uri).timeout(const Duration(seconds: 4));
        if (resp.statusCode == 200) {
          final List<dynamic> arr = jsonDecode(resp.body) as List<dynamic>;
          if (arr.isNotEmpty) {
            setState(() {
              final newTx = <Transaction>[];
              for (final e in arr) {
                final Map<String, dynamic> m = Map<String, dynamic>.from(e as Map);
                if (m.containsKey('total')) {
                  // server doc
                  final id = m['_id']?.toString() ?? DateTime.now().millisecondsSinceEpoch.toString();
                  final amount = (m['total'] is num) ? (m['total'] as num).toDouble() : double.tryParse('${m['total']}') ?? 0.0;
                  DateTime createdAt;
                  try {
                    createdAt = DateTime.parse(m['createdAt']);
                  } catch (_) {
                    createdAt = DateTime.now();
                  }
                  newTx.add(Transaction(id: id, amount: amount, timestamp: createdAt));
                  // speak
                  final payer = m['payerName'] ?? 'Unknown';
                  _speakServerTransaction(payer, amount, createdAt);
                } else {
                  // fallback to legacy Transaction shape
                  newTx.add(Transaction.fromJson(m));
                }
              }
              // insert new ones at the start
              for (final t in newTx.reversed) {
                _history.insert(0, t);
              }
              if (_history.length > 200) _history = _history.sublist(0, 200);
            });
            await _saveHistory();
          }
        }
      } catch (e) {
        // ignore polling errors
      }
    });
  }

  Future<void> _speakServerTransaction(String payer, double amount, DateTime at) async {
    final date = DateFormat('d MMM', 'en_US').format(at);
    final time = DateFormat('h:mm a', 'en_US').format(at);
    final amtStr = amount.toStringAsFixed(amount.truncateToDouble() == amount ? 0 : 2);
    final text = '$payer ne $date ko $time par ₹$amtStr pradan kiye. Dhanyawad.';
    try {
      await _tts.speak(text);
    } catch (_) {
      // ignore tts errors
    }
  }

  Future<void> _loadHistory() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_prefsKey);
    if (raw != null) {
      final List<dynamic> arr = jsonDecode(raw) as List<dynamic>;
      setState(() => _history = arr.map((e) => Transaction.fromJson(e as Map<String, dynamic>)).toList());
    }
  }

  Future<void> _saveHistory() async {
    final p = await SharedPreferences.getInstance();
    final raw = jsonEncode(_history.map((t) => t.toJson()).toList());
    await p.setString(_prefsKey, raw);
  }

  Future<void> _submitToServer(Map<String, dynamic> payload) async {
    try {
      const dartDefined = String.fromEnvironment('BASE_URL', defaultValue: '');
      final defaultHost = kIsWeb ? 'http://localhost:8081' : 'http://10.0.2.2:8081';
      final host = dartDefined.isNotEmpty ? dartDefined : defaultHost;
      final uri = Uri.parse('$host/api/submit');
      final resp = await http.post(uri, headers: {'Content-Type': 'application/json'}, body: jsonEncode(payload)).timeout(const Duration(seconds: 8));
      if (resp.statusCode == 200) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Saved to server')));
        // refresh history
        await _loadHistory();
      } else {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Server error: ${resp.statusCode}')));
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Network error: $e')));
    }
  }

 

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  void _toggleEnabled() async {
    setState(() => _enabled = !_enabled);

    if (_enabled) {
      // request permission
      final granted = await _gpay.requestPermission();
      if (!granted) {
        setState(() => _enabled = false);
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Permission denied')));
        return;
      }

      // start listening to mock transactions every 5 seconds
      _sub = _gpay.transactionsStream().listen((txs) async {
        final now = DateTime.now();
        final matched = txs.where((t) => _matchByTime(t, now)).toList();

        // add all incoming txs to history and persist
        setState(() {
          _history.insertAll(0, txs);
          // keep history reasonable length
          if (_history.length > 200) _history = _history.sublist(0, 200);
        });
        await _saveHistory();

        if (matched.isNotEmpty) {
          for (final t in matched) {
            // ignore: avoid_print
            print('Matched payment: ${t.id} amount=${t.amount} time=${t.timestamp}');
          }
          setState(() => _lastMatched = matched.map((m) => '${m.id} (${m.amount})').join(', '));
        }
      });
    } else {
      await _sub?.cancel();
      _sub = null;
    }
  }

  bool _matchByTime(Transaction t, DateTime now) {
    // simple matching: same year/month/day/hour/minute
    final a = t.timestamp;
    return a.year == now.year && a.month == now.month && a.day == now.day && a.hour == now.hour && a.minute == now.minute;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Payment Suno'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12.0),
            child: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Enable'),
                  Switch(value: _enabled, onChanged: (_) => _toggleEnabled()),
                ],
              ),
            ),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GroceryInput(onSubmit: _submitToServer),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Last matched:'),
                  const SizedBox(height: 8),
                  Text(_lastMatched, style: const TextStyle(fontWeight: FontWeight.bold)),
                ]),
                ElevatedButton(
                  onPressed: () async {
                    // navigate to history
                    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => HistoryPage(history: _history)));
                    // reload in case history changed
                    await _loadHistory();
                  },
                  child: const Text('History'),
                )
              ],
            ),
            const SizedBox(height: 24),
            const Text('Notes:'),
            const SizedBox(height: 8),
            const Text('- This app uses a mock Google Pay service because Google does not expose transaction history via a public API.'),
            const Text('- When enabled, the mock service emits transaction lists every 5 seconds. If any transaction timestamp matches current minute, it will be printed to console.'),
          ],
        ),
      ),
    );
  }
}

class HistoryPage extends StatelessWidget {
  final List<Transaction> history;

  const HistoryPage({super.key, required this.history});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Transaction History')),
      body: ListView.separated(
        padding: const EdgeInsets.all(8),
        itemCount: history.length,
        separatorBuilder: (_, __) => const Divider(),
        itemBuilder: (context, i) {
          final t = history[i];
          return ListTile(
            title: Text('₹${t.amount.toStringAsFixed(2)}'),
            subtitle: Text('${t.id} • ${t.timestamp.toLocal()}'),
            leading: const Icon(Icons.payment),
          );
        },
      ),
    );
  }
}

class GroceryInput extends StatefulWidget {
  final Future<void> Function(Map<String, dynamic> payload) onSubmit;

  const GroceryInput({super.key, required this.onSubmit});

  @override
  State<GroceryInput> createState() => _GroceryInputState();
}

class _GroceryInputState extends State<GroceryInput> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _amountCtrl = TextEditingController();
  final _qtyCtrl = TextEditingController(text: '1');
  final _payerCtrl = TextEditingController();
  List<Map<String, dynamic>> _items = [];

  void _addItem() {
    final name = _nameCtrl.text.trim();
    final amount = double.tryParse(_amountCtrl.text.trim());
    final qty = int.tryParse(_qtyCtrl.text.trim()) ?? 1;
    if (name.isEmpty || amount == null) return;
    setState(() {
      final now = DateTime.now().toIso8601String();
      final itemTotal = (amount * qty);
      _items.add({'name': name, 'amount': amount, 'qty': qty, 'total': itemTotal, 'datetime': now});
      _nameCtrl.clear();
      _amountCtrl.clear();
      _qtyCtrl.text = '1';
    });
  }

  double get _total => _items.fold(0.0, (p, e) => p + (e['total'] as double));

  Future<void> _submit() async {
    if (_items.isEmpty) return;
    final payer = _payerCtrl.text.trim();
    final payload = {'items': _items, 'total': _total, 'payerName': payer.isEmpty ? 'Unknown' : payer};
    await widget.onSubmit(payload);
    setState(() => _items = []);
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12.0),
        child: Column(
          children: [
            Form(
              key: _formKey,
              child: Row(children: [
                Expanded(child: TextFormField(controller: _nameCtrl, decoration: const InputDecoration(labelText: 'Grocery name'))),
                const SizedBox(width: 8),
                SizedBox(width: 100, child: TextFormField(controller: _amountCtrl, keyboardType: TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Unit ₹'))),
                const SizedBox(width: 8),
                SizedBox(width: 80, child: TextFormField(controller: _qtyCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Qty'))),
                const SizedBox(width: 8),
                SizedBox(width: 160, child: TextFormField(controller: _payerCtrl, decoration: const InputDecoration(labelText: 'Payer name (optional)'))),
                const SizedBox(width: 8),
                ElevatedButton(onPressed: _addItem, child: const Text('Add')),
              ]),
            ),
            const SizedBox(height: 8),
            if (_items.isNotEmpty)
              Column(children: [
                ..._items.asMap().entries.map((entry) {
                  final idx = entry.key;
                  final it = entry.value;
                  return ListTile(
                    title: Text(it['name']),
                    subtitle: Text('Qty: ${it['qty']} • ${it['datetime']}'),
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      Text('₹${(it['total'] as double).toStringAsFixed(2)}'),
                      const SizedBox(width: 8),
                      IconButton(icon: const Icon(Icons.delete), onPressed: () {
                        setState(() {
                          _items.removeAt(idx);
                        });
                      })
                    ]),
                  );
                }),
                const Divider(),
                Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text('Total: ₹${_total.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.bold)), ElevatedButton(onPressed: _submit, child: const Text('Submit'))])
              ])
            else
              const SizedBox.shrink(),
          ],
        ),
      ),
    );
  }
}

 
