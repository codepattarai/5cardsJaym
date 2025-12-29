
// main.dart — 5 Cards Jay (native Flutter implementation)
// Author: Satheesh + Copilot
// Description: Native Flutter widgets and logic replicating the tested HTML app.
// Features:
//  - Dashboard: add players, select starter, set threshold, reset controls.
//  - New Round: hand totals input, Show declaration, compute/undo, open-card rotation.
//  - Scoreboard: totals, eliminated badges, winner banner, CSV export.
//  - Rules dialog.
//  - Theme toggle (light/dark).
//
// Pubspec additions:
// dependencies:
//   share_plus: ^10.0.0
//   path_provider: ^2.1.3
//
// Notes:
// - Elimination at 151+ total.
// - Show allowed only at/below threshold. Wrong show if (showerTotal > threshold) OR (any other active player has <= shower’s total).
// - Open card recipient rotates clockwise from Starter, skipping eliminated players.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

void main() => runApp(const FiveCardsJayApp());

class FiveCardsJayApp extends StatefulWidget {
  const FiveCardsJayApp({super.key});
  @override
  State<FiveCardsJayApp> createState() => _FiveCardsJayAppState();
}

class _FiveCardsJayAppState extends State<FiveCardsJayApp> {
  ThemeMode _themeMode = ThemeMode.system;

  void _setThemeMode(ThemeMode mode) => setState(() => _themeMode = mode);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '5 Cards Jay',
      debugShowCheckedModeBanner: false,
      themeMode: _themeMode,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo, brightness: Brightness.dark),
        useMaterial3: true,
      ),
      home: GameHome(
        onThemeChange: _setThemeMode,
        themeMode: _themeMode,
      ),
    );
  }
}

// -------------------------------
// Domain models & game state
// -------------------------------

class Player {
  final String id;
  final String name;
  int total;            // cumulative score
  bool eliminated;      // 151+ => eliminated
  final List<int> perRound; // history of that player's added points

  Player({
    required this.id,
    required this.name,
    this.total = 0,
    this.eliminated = false,
    List<int>? perRound,
  }) : perRound = perRound ?? [];

  Player copy() => Player(
        id: id,
        name: name,
        total: total,
        eliminated: eliminated,
        perRound: List<int>.from(perRound),
      );
}

class GameState {
  List<Player> players = [];
  int showThreshold = 13;
  int roundNumber = 1;
  int? starterIndex; // index in players list
  // stack of snapshots for undo:
  final List<_Snapshot> _history = [];

  bool get hasStarter => starterIndex != null && starterIndex! >= 0 && starterIndex! < players.length;

  List<Player> get activePlayers => players.where((p) => !p.eliminated).toList();

  bool get hasWinner => activePlayers.length == 1 && players.length >= 1;
  Player? get winner => hasWinner ? activePlayers.first : null;

  // Compute open card recipient for current round.
  // Rotation: clockwise from Starter; eliminated players are skipped.
  Player? openCardRecipientForRound(int round) {
    if (!hasStarter || activePlayers.isEmpty) return null;
    // Walk seats starting from starterIndex, advance (round-1) active steps
    int steps = (round - 1);
    int idx = starterIndex!;
    // if current seat eliminated, we still count steps over active players only
    while (steps > 0) {
      idx = (idx + 1) % players.length;
      if (!players[idx].eliminated) {
        steps--;
      }
    }
    // Ensure resulting seat is active; if not, move forward to next active
    int safe = 0;
    while (players[idx].eliminated) {
      idx = (idx + 1) % players.length;
      if (++safe > players.length) return null;
    }
    return players[idx];
  }

  // Snapshot management for Undo
  void pushSnapshot() {
    _history.add(_Snapshot(
      roundNumber: roundNumber,
      showThreshold: showThreshold,
      starterIndex: starterIndex,
      players: players.map((p) => p.copy()).toList(),
    ));
  }

  bool undo() {
    if (_history.isEmpty) return false;
    final snap = _history.removeLast();
    roundNumber = snap.roundNumber;
    showThreshold = snap.showThreshold;
    starterIndex = snap.starterIndex;
    players = snap.players.map((p) => p.copy()).toList();
    return true;
  }

  void resetScores() {
    pushSnapshot();
    for (final p in players) {
      p.total = 0;
      p.eliminated = false;
      p.perRound.clear();
    }
    roundNumber = 1;
  }

  void resetPlayers() {
    pushSnapshot();
    players.clear();
    roundNumber = 1;
    starterIndex = null;
  }
}

class _Snapshot {
  final int roundNumber;
  final int showThreshold;
  final int? starterIndex;
  final List<Player> players;

  _Snapshot({
    required this.roundNumber,
    required this.showThreshold,
    required this.starterIndex,
    required this.players,
  });
}

// -------------------------------
// UI: Home with tabs
// -------------------------------

class GameHome extends StatefulWidget {
  final ThemeMode themeMode;
  final void Function(ThemeMode) onThemeChange;

  const GameHome({
    super.key,
    required this.onThemeChange,
    required this.themeMode,
  });

  @override
  State<GameHome> createState() => _GameHomeState();
}

class _GameHomeState extends State<GameHome> with TickerProviderStateMixin {
  final GameState state = GameState();

  // Input controls for "New Round"
  final Map<String, TextEditingController> _handControllers = {};
  String? _showerId; // player who declared show
  bool _computeLocked = false; // prevent double compute taps

  @override
  void dispose() {
    for (final c in _handControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _ensureControllers() {
    for (final p in state.players) {
      _handControllers.putIfAbsent(p.id, () => TextEditingController());
    }
    // prune old controllers
    final ids = state.players.map((p) => p.id).toSet();
    final removeList = _handControllers.keys.where((id) => !ids.contains(id)).toList();
    for (final id in removeList) {
      _handControllers[id]?.dispose();
      _handControllers.remove(id);
    }
  }

  void _addPlayerDialog() {
    if (state.players.length >= 18) {
      _toast('Max 18 players reached.');
      return;
    }
    final nameCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add player'),
        content: TextField(
          controller: nameCtrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Name',
            hintText: 'e.g., Alex',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () {
              final name = nameCtrl.text.trim();
              if (name.isEmpty) return;
              setState(() {
                final id = '${DateTime.now().microsecondsSinceEpoch}_${state.players.length}';
                state.players.add(Player(id: id, name: name));
                _ensureControllers();
              });
              Navigator.pop(ctx);
            },
            child: const Text('Add'),
          ),
        ],
      ),
    );
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _exportCsv() async {
    if (state.players.isEmpty) {
      _toast('No players to export.');
      return;
    }
    final headers = ['Player', 'Total', 'Eliminated', ...List.generate(state.roundNumber - 1, (i) => 'Round ${i + 1}')];
    final rows = <List<String>>[];
    for (final p in state.players) {
      final r = <String>[
        p.name,
        p.total.toString(),
        p.eliminated ? 'Yes' : 'No',
      ];
      for (int i = 0; i < state.roundNumber - 1; i++) {
        r.add(i < p.perRound.length ? p.perRound[i].toString() : '');
      }
      rows.add(r);
    }
    final csv = StringBuffer();
    csv.writeln(headers.map(_escapeCsv).join(','));
    for (final r in rows) {
      csv.writeln(r.map(_escapeCsv).join(','));
    }
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/five_cards_jay_${DateTime.now().millisecondsSinceEpoch}.csv');
      await file.writeAsString(csv.toString(), encoding: utf8);
      _toast('Saved: ${file.path}');
      await Share.shareXFiles([XFile(file.path)], text: '5 Cards Jay — CSV Export');
    } catch (e) {
      _toast('Export failed: $e');
    }
  }

  String _escapeCsv(String s) {
    final needsQuotes = s.contains(',') || s.contains('"') || s.contains('\n');
    final val = s.replaceAll('"', '""');
    return needsQuotes ? '"$val"' : val;
  }

  void _showRules() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Game Rules — 5 Cards Jay'),
        scrollable: true,
        content: const SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('1) Card Values', style: TextStyle(fontWeight: FontWeight.bold)),
              SizedBox(height: 6),
              Text('• Ace = 1\n• 2–10 = face value\n• Jack / Queen / King = 10\n• Joker & Open Joker = 0'),
              SizedBox(height: 10),
              Text('2) Setup', style: TextStyle(fontWeight: FontWeight.bold)),
              SizedBox(height: 6),
              Text('• Recommended up to 18 players (≈6 packs). Seat players clockwise.\n'
                  '• Choose a Starter (Round 1 receives the first open card).\n'
                  '• Set Show threshold (default 13).\n'
                  '• Dealing: The player before the Starter deals 5 cards to each player (clockwise) and flips the open card to the Starter.\n'
                  '• Joker selection: The player before the Dealer cuts the pack and draws a random card to designate as the Joker. '
                  'If the drawn card is 8♠, then all 8s (any suit) count as 0 points for that round.'),
              SizedBox(height: 10),
              Text('3) Turn Mechanics', style: TextStyle(fontWeight: FontWeight.bold)),
              SizedBox(height: 6),
              Text('• Discard one or more cards (face‑up) to the open discard pile.\n'
                  '• Then either draw from the face‑down deck or pick the previous player\'s top discard (the open card).\n'
                  '• Arrange hands to minimize totals. If the deck runs out, shuffle the open discards and continue.'),
              SizedBox(height: 10),
              Text('4) Open Card Rotation', style: TextStyle(fontWeight: FontWeight.bold)),
              SizedBox(height: 6),
              Text('At the start of each round, the open card recipient rotates clockwise from the Starter. Eliminated players are skipped.'),
              SizedBox(height: 10),
              Text('5) Declaring Show', style: TextStyle(fontWeight: FontWeight.bold)),
              SizedBox(height: 6),
              Text('• Show allowed only at or below the threshold (≤ 13 by default).\n'
                  '• Wrong Show: if Shower\'s total > threshold OR any other active player has ≤ Shower\'s total → Shower +25; others 0.\n'
                  '• Successful Show: Shower 0; all others add their hand totals.'),
              SizedBox(height: 10),
              Text('6) Elimination & Winner', style: TextStyle(fontWeight: FontWeight.bold)),
              SizedBox(height: 6),
              Text('• Players are eliminated at 151+ total points.\n'
                  '• When only one active player remains, they are the Winner (shown on Dashboard and a trophy banner on Scoreboard).'),
              SizedBox(height: 10),
              Text('7) Tips', style: TextStyle(fontWeight: FontWeight.bold)),
              SizedBox(height: 6),
              Text('Picking an open high card (e.g., J=10) is useful only if it helps you discard pairs/sets later. Track the Next Open Card → to plan.'),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    _ensureControllers();
    final tabController = TabController(length: 3, vsync: this);

    return Scaffold(
      appBar: AppBar(
        title: const Text('5 Cards Jay — Scoring Sheet'),
        actions: [
          IconButton(
            tooltip: 'Rules',
            icon: const Icon(Icons.help_outline),
            onPressed: _showRules,
          ),
          PopupMenuButton<String>(
            tooltip: 'Theme',
            icon: const Icon(Icons.color_lens),
            onSelected: (val) {
              switch (val) {
                case 'system':
                  widget.onThemeChange(ThemeMode.system);
                  break;
                case 'light':
                  widget.onThemeChange(ThemeMode.light);
                  break;
                case 'dark':
                  widget.onThemeChange(ThemeMode.dark);
                  break;
              }
            },
            itemBuilder: (ctx) => const [
              PopupMenuItem(value: 'system', child: Text('System theme')),
              PopupMenuItem(value: 'light', child: Text('Light theme')),
              PopupMenuItem(value: 'dark', child: Text('Dark theme')),
            ],
          ),
        ],
        bottom: TabBar(
          controller: tabController,
          tabs: const [
            Tab(icon: Icon(Icons.dashboard), text: 'Dashboard'),
            Tab(icon: Icon(Icons.play_circle_fill), text: 'New Round'),
            Tab(icon: Icon(Icons.leaderboard), text: 'Scoreboard'),
          ],
        ),
      ),
      body: TabBarView(
        controller: tabController,
        children: [
          _buildDashboard(),
          _buildNewRound(),
          _buildScoreboard(),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _exportCsv,
        label: const Text('Export CSV'),
        icon: const Icon(Icons.file_download),
      ),
    );
  }

  // -------------------------------
  // Dashboard
  // -------------------------------
  Widget _buildDashboard() {
    final openRecipient = state.openCardRecipientForRound(state.roundNumber);
    return Padding(
      padding: const EdgeInsets.all(16),
      child: ListView(
        children: [
          Row(
            children: [
              ElevatedButton.icon(
                icon: const Icon(Icons.person_add),
                label: const Text('Add player'),
                onPressed: _addPlayerDialog,
              ),
              const SizedBox(width: 12),
              Tooltip(
                message: 'Reset all totals to 0 (keep players)',
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.restart_alt),
                  label: const Text('Reset Scores'),
                  onPressed: state.players.isEmpty ? null : () => setState(() => state.resetScores()),
                ),
              ),
              const SizedBox(width: 12),
              Tooltip(
                message: 'Remove all players and clear game',
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.delete_forever),
                  label: const Text('Reset Players'),
                  onPressed: state.players.isEmpty ? null : () => setState(() => state.resetPlayers()),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          Wrap(
            spacing: 16,
            runSpacing: 16,
            children: [
              _tile(
                title: 'Show threshold',
                child: Row(
                  children: [
                    Expanded(
                      child: Slider(
                        min: 5,
                        max: 30,
                        divisions: 25,
                        label: state.showThreshold.toString(),
                        value: state.showThreshold.toDouble(),
                        onChanged: (v) => setState(() => state.showThreshold = v.toInt()),
                      ),
                    ),
                    SizedBox(
                      width: 64,
                      child: TextFormField(
                        initialValue: state.showThreshold.toString(),
                        decoration: const InputDecoration(suffixText: 'pts'),
                        keyboardType: TextInputType.number,
                        onChanged: (s) {
                          final v = int.tryParse(s) ?? state.showThreshold;
                          setState(() => state.showThreshold = v.clamp(5, 100));
                        },
                      ),
                    ),
                  ],
                ),
              ),
              _tile(
                title: 'Select Starter',
                child: DropdownButton<int>(
                  isExpanded: true,
                  value: state.hasStarter ? state.starterIndex : null,
                  hint: const Text('Choose Round 1 Starter'),
                  items: [
                    for (int i = 0; i < state.players.length; i++)
                      DropdownMenuItem(
                        value: i,
                        child: Text(state.players[i].name),
                      )
                  ],
                  onChanged: (v) => setState(() => state.starterIndex = v),
                ),
              ),
              _tile(
                title: 'Open Card (Round ${state.roundNumber})',
                child: Text(openRecipient != null
                    ? 'Recipient: ${openRecipient.name}'
                    : 'Select a Starter to determine Open Card recipient'),
              ),
            ],
          ),
          const SizedBox(height: 24),
          _tile(
            title: 'Players',
            child: Column(
              children: [
                if (state.players.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(8.0),
                    child: Text('Add 2–18 players to begin.'),
                  ),
                for (int i = 0; i < state.players.length; i++)
                  ListTile(
                    leading: CircleAvatar(child: Text('${i + 1}')),
                    title: Text(state.players[i].name),
                    subtitle: Text('Total: ${state.players[i].total}'),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (state.players[i].eliminated)
                          const Chip(
                            label: Text('Eliminated', style: TextStyle(color: Colors.white)),
                            backgroundColor: Colors.red,
                          ),
                        IconButton(
                          tooltip: 'Remove player',
                          icon: const Icon(Icons.remove_circle_outline),
                          onPressed: () {
                            setState(() {
                              state.pushSnapshot();
                              state.players.removeAt(i);
                              if (state.players.isEmpty) state.starterIndex = null;
                              else if (state.starterIndex != null) {
                                // Keep starterIndex in range
                                state.starterIndex = state.starterIndex!.clamp(0, state.players.length - 1);
                              }
                            });
                          },
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          if (state.hasWinner)
            Card(
              color: Colors.amber.shade100,
              child: ListTile(
                leading: const Icon(Icons.emoji_events, color: Colors.deepOrange),
                title: const Text('Winner'),
                subtitle: Text(state.winner!.name),
              ),
            ),
        ],
      ),
    );
  }

  // -------------------------------
  // New Round
  // -------------------------------
  Widget _buildNewRound() {
    final openRecipient = state.openCardRecipientForRound(state.roundNumber);
    final active = state.activePlayers;
    final canCompute = state.players.length >= 2 && state.hasStarter && active.isNotEmpty;

    return Padding(
      padding: const EdgeInsets.all(16),
      child: ListView(
        children: [
          Row(
            children: [
              Expanded(
                child: Card(
                  child: ListTile(
                    leading: const Icon(Icons.rotate_right),
                    title: const Text('Next Open Card →'),
                    subtitle: Text(openRecipient != null
                        ? openRecipient.name
                        : 'Select Starter on Dashboard'),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _tile(
                  title: 'Show declared by',
                  child: DropdownButton<String>(
                    isExpanded: true,
                    value: _showerId,
                    hint: const Text('Select the Shower'),
                    items: [
                      for (final p in active)
                        DropdownMenuItem(value: p.id, child: Text(p.name)),
                    ],
                    onChanged: (v) => setState(() => _showerId = v),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _tile(
            title: 'Enter hand totals (0–100) — Round ${state.roundNumber}',
            child: Column(
              children: [
                for (final p in state.players)
                  Opacity(
                    opacity: p.eliminated ? 0.5 : 1.0,
                    child: ListTile(
                      leading: Icon(p.eliminated ? Icons.block : Icons.person),
                      title: Text(p.name),
                      subtitle: p.eliminated
                          ? const Text('Eliminated')
                          : TextField(
                              controller: _handControllers[p.id],
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                hintText: 'Enter 0–100',
                              ),
                              onChanged: (v) {
                                // Optional: further validation live
                              },
                            ),
                      trailing: Text('Total: ${p.total}'),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              ElevatedButton.icon(
                icon: const Icon(Icons.calculate),
                label: const Text('Compute & Add Round'),
                onPressed: (!canCompute || _computeLocked) ? null : _computeRound,
              ),
              const SizedBox(width: 12),
              OutlinedButton.icon(
                icon: const Icon(Icons.undo),
                label: const Text('Undo Last Round'),
                onPressed: state._history.isEmpty ? null : () {
                  setState(() {
                    final ok = state.undo();
                    if (ok) {
                      _toast('Round undone.');
                      // Keep shower as null to avoid accidental recompute
                      _showerId = null;
                      for (final c in _handControllers.values) {
                        c.clear();
                      }
                    }
                  });
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _computeRound() {
    // Guard
    final shower = state.players.firstWhere((p) => p.id == _showerId, orElse: () => Player(id: '', name: ''));
    if (shower.id.isEmpty) {
      _toast('Select who declared the Show.');
      return;
    }
    // Collect hand totals for active players; eliminated players ignore input
    final handTotals = <String, int>{};
    for (final p in state.players) {
      if (p.eliminated) continue;
      final raw = _handControllers[p.id]?.text.trim() ?? '';
      final val = int.tryParse(raw);
      if (val == null || val < 0 || val > 100) {
        _toast('Invalid hand total for ${p.name}. Enter 0–100.');
        return;
      }
      handTotals[p.id] = val;
    }
    // Ensure shower is active & has a total
    if (!handTotals.containsKey(shower.id)) {
      _toast('Shower must be an active player with a hand total.');
      return;
    }

    // Lock compute to prevent double taps
    setState(() => _computeLocked = true);
    state.pushSnapshot();

    // Apply show rules:
    // Wrong Show if shower total > threshold OR any other active total <= shower total
    final showerTotal = handTotals[shower.id]!;
    final wrongShowBecauseThreshold = showerTotal > state.showThreshold;
    bool anyOtherLessOrEqual = false;
    for (final entry in handTotals.entries) {
      if (entry.key == shower.id) continue;
      if (entry.value <= showerTotal) {
        anyOtherLessOrEqual = true;
        break;
      }
    }
    final isWrongShow = wrongShowBecauseThreshold || anyOtherLessOrEqual;

    if (isWrongShow) {
      for (final p in state.players) {
        if (p.eliminated) continue;
        int add = (p.id == shower.id) ? 25 : 0;
        p.perRound.add(add);
        p.total += add;
        if (p.total >= 151) p.eliminated = true;
      }
      _toast('Wrong Show: ${shower.name} +25; others +0.');
    } else {
      // Successful show: Shower 0; others add their totals
      for (final p in state.players) {
        if (p.eliminated) continue;
        int add = (p.id == shower.id) ? 0 : handTotals[p.id] ?? 0;
        p.perRound.add(add);
        p.total += add;
        if (p.total >= 151) p.eliminated = true;
      }
      _toast('Successful Show: ${shower.name} +0; others add hand totals.');
    }

    // Advance round
    state.roundNumber += 1;

    // Clear UI inputs
    for (final c in _handControllers.values) {
      c.clear();
    }
    _showerId = null;

    // Release lock
    setState(() => _computeLocked = false);
  }

  // -------------------------------
  // Scoreboard
  // -------------------------------
  Widget _buildScoreboard() {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: ListView(
        children: [
          Card(
            child: DataTable(
              columns: const [
                DataColumn(label: Text('#')),
                DataColumn(label: Text('Player')),
                DataColumn(label: Text('Total')),
                DataColumn(label: Text('Status')),
              ],
              rows: [
                for (int i = 0; i < state.players.length; i++)
                  DataRow(
                    cells: [
                      DataCell(Text('${i + 1}')),
                      DataCell(Text(state.players[i].name)),
                      DataCell(Text('${state.players[i].total}')),
                      DataCell(
                        state.players[i].eliminated
                            ? const Chip(
                                label: Text('Eliminated', style: TextStyle(color: Colors.white)),
                                backgroundColor: Colors.red,
                              )
                            : const Text('Active'),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Wrap(
            spacing: 8,
            children: [
              ElevatedButton.icon(
                icon: const Icon(Icons.file_download),
                label: const Text('Export CSV'),
                onPressed: _exportCsv,
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.print),
                label: const Text('Print (tip)'),
                onPressed: () {
                  _toast('Tip: Export CSV and print/share via your device. '
                      'Alternatively, integrate a PDF plugin if needed.');
                },
              ),
            ],
          ),
          const SizedBox(height: 24),
          if (state.hasWinner)
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.amber.shade100,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.amber.shade300),
              ),
              child: Row(
                children: [
                  const Icon(Icons.emoji_events, color: Colors.deepOrange, size: 32),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Winner: ${state.winner!.name}',
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  // -------------------------------
  // Helpers
  // -------------------------------
  Widget _tile({required String title, required Widget child}) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            child,
          ],
        ),
      ),
    );
  }
}
