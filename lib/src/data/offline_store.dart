import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:app/src/models/expense_model.dart';
import 'package:app/src/models/todo_model.dart';
import 'package:app/src/models/vault_model.dart';
import 'package:app/src/services/api_service.dart';
import 'package:app/src/services/auth_service.dart';

/// Offline-first data store acting as the local Single Source of Truth (SSOT).
/// Preloaded with realistic Indian Rupee (₹) dummy datasets.
class OfflineStore extends ChangeNotifier {
  OfflineStore._internal() {
    loadPersistedVaultData();
    loadPersistedNotesData();
    loadPersistedExpensesData();
  }

  static final OfflineStore instance = OfflineStore._internal();

  final ApiService _apiService = ApiService();

  final List<ExpenseItem> _expenses = [];
  final List<TodoItem> _todos = [];
  final List<VaultItem> _vaultItems = [];
  final List<VaultCategory> _vaultCategories = [
    const VaultCategory(id: 'work', name: 'Work', emoji: 'briefcase'),
    const VaultCategory(id: 'individual', name: 'Individual', emoji: 'user'),
    const VaultCategory(id: 'financial', name: 'Financial', emoji: 'credit-card'),
  ];

  bool _isVaultSyncing = false;
  String? _vaultSyncError;
  DateTime? _lastVaultSyncTime;
  final List<String> _pendingVaultDeletes = [];

  bool _isNotesSyncing = false;
  String? _notesSyncError;
  DateTime? _lastNotesSyncTime;

  bool _isExpensesSyncing = false;
  String? _expensesSyncError;
  DateTime? _lastExpensesSyncTime;
  ExpenseStatsModel? _expenseStats;
  final List<String> _pendingExpenseDeletes = [];

  bool get isVaultSyncing => _isVaultSyncing;
  String? get vaultSyncError => _vaultSyncError;
  DateTime? get lastVaultSyncTime => _lastVaultSyncTime;

  bool get isNotesSyncing => _isNotesSyncing;
  String? get notesSyncError => _notesSyncError;
  DateTime? get lastNotesSyncTime => _lastNotesSyncTime;

  bool get isExpensesSyncing => _isExpensesSyncing;
  String? get expensesSyncError => _expensesSyncError;
  DateTime? get lastExpensesSyncTime => _lastExpensesSyncTime;
  ExpenseStatsModel? get expenseStats => _expenseStats;

  static const String _keyVaultItems = 'offline_vault_items';
  static const String _keyVaultCategories = 'offline_vault_categories';
  static const String _keyVaultPendingDeletes = 'offline_vault_pending_deletes';
  static const String _keyNotesData = 'offline_notes_data_v1';
  static const String _keyExpensesData = 'offline_expenses_data_v1';
  static const String _keyExpensesStats = 'offline_expenses_stats_v1';
  static const String _keyExpensesPendingDeletes = 'offline_expenses_pending_deletes_v1';

  List<ExpenseItem> get expenses => List.unmodifiable(_expenses);
  List<TodoItem> get todos => List.unmodifiable(_todos);
  List<VaultItem> get vaultItems => List.unmodifiable(_vaultItems);
  List<VaultCategory> get vaultCategories => List.unmodifiable(_vaultCategories);

  Future<void> _persistVaultData() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final itemsJson = jsonEncode(_vaultItems.map((e) => e.toJson()).toList());
      final catsJson = jsonEncode(_vaultCategories.map((e) => e.toJson()).toList());
      final pendingJson = jsonEncode(_pendingVaultDeletes);

      await prefs.setString(_keyVaultItems, itemsJson);
      await prefs.setString(_keyVaultCategories, catsJson);
      await prefs.setString(_keyVaultPendingDeletes, pendingJson);
    } catch (e) {
      debugPrint('[OfflineStore] Failed to persist vault data: $e');
    }
  }

  Future<void> loadPersistedVaultData() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final itemsStr = prefs.getString(_keyVaultItems);
      final catsStr = prefs.getString(_keyVaultCategories);
      final pendingStr = prefs.getString(_keyVaultPendingDeletes);

      if (pendingStr != null && pendingStr.isNotEmpty) {
        final List<dynamic> list = jsonDecode(pendingStr);
        _pendingVaultDeletes.clear();
        _pendingVaultDeletes.addAll(list.map((e) => e.toString()));
      }

      if (catsStr != null && catsStr.isNotEmpty) {
        final List<dynamic> list = jsonDecode(catsStr);
        final loadedCats = list.map((e) => VaultCategory.fromJson(e as Map<String, dynamic>)).toList();
        if (loadedCats.isNotEmpty) {
          _vaultCategories.clear();
          _vaultCategories.addAll(loadedCats);
        }
      }

      if (itemsStr != null) {
        final List<dynamic> list = jsonDecode(itemsStr);
        final loadedItems = list.map((e) => VaultItem.fromJson(e as Map<String, dynamic>)).toList();
        _vaultItems.clear();
        for (final item in loadedItems) {
          String cleanGroup = item.group;
          if (RegExp(r'^[0-9a-fA-F]{24}$').hasMatch(cleanGroup) ||
              cleanGroup.startsWith('local_') ||
              cleanGroup.startsWith('vault_')) {
            final match = _vaultCategories.firstWhere(
              (c) => c.serverId == cleanGroup || c.id == cleanGroup,
              orElse: () => _vaultCategories.isNotEmpty
                  ? _vaultCategories.first
                  : const VaultCategory(id: 'work', name: 'Work', emoji: '📁'),
            );
            cleanGroup = match.name;
          }
          _vaultItems.add(item.copyWith(group: cleanGroup));
        }
        notifyListeners();
        return;
      }
    } catch (e) {
      debugPrint('[OfflineStore] Failed to load persisted vault data: $e');
    }
  }

  void addVaultCategory({required String name, required String emoji}) {
    final trimmedName = name.trim();
    final id = trimmedName.toLowerCase().replaceAll(RegExp(r'\s+'), '_');
    if (_vaultCategories.any((c) => c.name.toLowerCase() == trimmedName.toLowerCase())) {
      return;
    }
    final newCat = VaultCategory(
      id: id,
      name: trimmedName,
      emoji: emoji,
      isSynced: false,
    );
    _vaultCategories.add(newCat);
    _persistVaultData();
    notifyListeners();

    // Background push to live db if authenticated
    _syncSingleCategoryToLiveDb(newCat);
  }

  Future<void> _syncSingleCategoryToLiveDb(VaultCategory cat) async {
    final token = AuthService.instance.token;
    if (token == null || token.isEmpty) return;

    try {
      final res = await _apiService.createVaultGroup(
        token: token,
        name: cat.name,
        icon: cat.emoji,
      );
      final serverId = res['_id']?.toString() ?? res['id']?.toString();
      if (serverId != null) {
        final idx = _vaultCategories.indexWhere((c) => c.id == cat.id || c.name.toLowerCase() == cat.name.toLowerCase());
        if (idx != -1) {
          _vaultCategories[idx] = _vaultCategories[idx].copyWith(serverId: serverId, isSynced: true);
          _persistVaultData();
          notifyListeners();
        }
      }
    } catch (e) {
      debugPrint('[OfflineStore] Background addVaultCategory sync: $e');
    }
  }

  // Currency Formatter for Indian Rupees (₹)
  static String formatRupees(double amount, {bool showSign = true}) {
    final isNegative = amount < 0;
    final absAmount = amount.abs();
    final parts = absAmount.toStringAsFixed(2).split('.');
    final integerPart = parts[0];
    final decimalPart = parts[1];

    // Format according to Indian numbering system (e.g. 1,00,000.00)
    String formattedInt = '';
    if (integerPart.length <= 3) {
      formattedInt = integerPart;
    } else {
      final lastThree = integerPart.substring(integerPart.length - 3);
      final remaining = integerPart.substring(0, integerPart.length - 3);
      final buffer = StringBuffer();
      for (var i = 0; i < remaining.length; i++) {
        if (i > 0 && (remaining.length - i) % 2 == 0) {
          buffer.write(',');
        }
        buffer.write(remaining[i]);
      }
      formattedInt = '${buffer.toString()},$lastThree';
    }

    if (showSign && isNegative) {
      return '-₹$formattedInt.$decimalPart';
    } else if (showSign && !isNegative && amount > 0) {
      return '₹$formattedInt.$decimalPart';
    }
    return '₹$formattedInt.$decimalPart';
  }

  // Expense Aggregated Statistics
  double get totalIncome => _expenses
      .where((e) => e.isIncome)
      .fold(0.0, (sum, item) => sum + item.amount);

  double get totalExpenses => _expenses
      .where((e) => e.isExpense)
      .fold(0.0, (sum, item) => sum + item.amount);

  double get totalBorrowed => _expenses
      .where((e) => e.isBorrowed && !e.isSettled)
      .fold(0.0, (sum, item) => sum + item.amount);

  double get netBalance => totalIncome - totalExpenses - totalBorrowed;

  int get pendingTodosCount => _todos.where((t) => !t.isCompleted).length;

  // CRUD Operations (Instant Offline Mutations + Live API sync)
  Future<void> addExpense({
    required String title,
    String category = 'Other',
    required double amount,
    required String type,
    String payUsing = 'UPI',
    String status = 'Completed',
    String? lenderName,
    String borrowedType = 'Self',
    DateTime? date,
    String? notes,
  }) async {
    final transactionDate = date ?? DateTime.now();
    final localItem = ExpenseItem(
      id: 'local_exp_${DateTime.now().millisecondsSinceEpoch}',
      title: title,
      category: category,
      amount: amount,
      date: transactionDate,
      type: type,
      payUsing: payUsing,
      status: status,
      lenderName: lenderName,
      borrowedType: borrowedType,
      notes: notes,
      isSynced: false,
    );
    _expenses.insert(0, localItem);
    _expenseStats = null;
    await _persistExpensesData();
    notifyListeners();

    // Sync with remote API if user is authenticated
    final token = AuthService.instance.token;
    if (token != null && token.isNotEmpty) {
      try {
        final payload = <String, dynamic>{
          'description': title,
          'amount': amount,
          'transactionType': type,
          'status': status,
          'transactionDate': transactionDate.toIso8601String(),
          if (notes != null && notes.isNotEmpty) 'notes': notes,
        };
        if (type.toLowerCase() == 'borrowed') {
          payload['lenderName'] = (lenderName != null && lenderName.isNotEmpty) ? lenderName : 'Personal';
          payload['borrowedType'] = borrowedType;
        } else {
          payload['payUsing'] = payUsing;
          payload['category'] = category;
        }

        final res = await _apiService.createExpense(token: token, data: payload);
        if (res['_id'] != null) {
          final index = _expenses.indexWhere((e) => e.id == localItem.id);
          if (index != -1) {
            _expenses[index] = ExpenseItem.fromJson(res);
            await _persistExpensesData();
            notifyListeners();
          }
        }
        syncExpensesWithLiveDb(silent: true);
      } catch (e) {
        debugPrint('[OfflineStore] Failed to post expense to API: $e');
      }
    }
  }

  Future<void> deleteExpense(String id) async {
    _expenses.removeWhere((item) => item.id == id);
    _expenseStats = null;
    if (!id.startsWith('local_') && !_pendingExpenseDeletes.contains(id)) {
      _pendingExpenseDeletes.add(id);
    }
    notifyListeners();
    await _persistExpensesData();

    final token = AuthService.instance.token;
    if (token != null && token.isNotEmpty && !id.startsWith('local_')) {
      try {
        await _apiService.deleteExpense(token: token, id: id);
        _pendingExpenseDeletes.remove(id);
        await _persistExpensesData();
        syncExpensesWithLiveDb(silent: true);
      } catch (e) {
        debugPrint('[OfflineStore] Failed to delete expense on server (queued locally): $e');
      }
    }
  }

  Future<void> settleBorrowedExpense({
    required String id,
    required String settledUsing,
  }) async {
    final idx = _expenses.indexWhere((e) => e.id == id);
    if (idx == -1) return;

    final existing = _expenses[idx];
    final updated = existing.copyWith(
      isSettled: true,
      payUsing: settledUsing,
      status: 'Completed',
      lastPaidAmount: existing.amount,
      isSynced: false,
    );
    _expenses[idx] = updated;
    _expenseStats = null;
    await _persistExpensesData();
    notifyListeners();

    final token = AuthService.instance.token;
    if (token != null && token.isNotEmpty && !id.startsWith('local_')) {
      try {
        final payload = <String, dynamic>{
          'oldBillId': id,
          'description': 'Repayment of ₹${existing.amount.toStringAsFixed(2)}',
          'amount': existing.amount,
          'transactionType': 'Borrowed',
          'lenderName': existing.lenderName ?? 'Lender',
          'borrowedType': existing.borrowedType ?? 'Self',
          'payUsing': settledUsing,
          'status': 'Completed',
          'transactionDate': DateTime.now().toIso8601String(),
        };
        await _apiService.createExpense(token: token, data: payload);
        syncExpensesWithLiveDb(silent: true);
      } catch (e) {
        debugPrint('[OfflineStore] Failed to post repayment to server: $e');
      }
    }
  }

  Future<void> _persistExpensesData() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final listJson = jsonEncode(_expenses.map((e) => e.toJson()).toList());
      await prefs.setString(_keyExpensesData, listJson);
      await prefs.setString(_keyExpensesPendingDeletes, jsonEncode(_pendingExpenseDeletes));
      if (_expenseStats != null && _expenses.isNotEmpty) {
        await prefs.setString(_keyExpensesStats, jsonEncode(_expenseStats!.toJson()));
      } else {
        _expenseStats = null;
        await prefs.remove(_keyExpensesStats);
      }
    } catch (e) {
      debugPrint('[OfflineStore] Failed to persist expenses data: $e');
    }
  }

  Future<void> loadPersistedExpensesData() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final pendingDelStr = prefs.getString(_keyExpensesPendingDeletes);
      if (pendingDelStr != null && pendingDelStr.isNotEmpty) {
        final List<dynamic> delList = jsonDecode(pendingDelStr);
        _pendingExpenseDeletes
          ..clear()
          ..addAll(delList.map((e) => e.toString()));
      }

      final listStr = prefs.getString(_keyExpensesData);
      if (listStr != null) {
        final List<dynamic> list = jsonDecode(listStr);
        final loaded = list
            .whereType<Map<String, dynamic>>()
            .map((e) => ExpenseItem.fromJson(e))
            .where((e) => !_pendingExpenseDeletes.contains(e.id))
            .toList();
        _expenses.clear();
        _expenses.addAll(loaded);
      }
      final statsStr = prefs.getString(_keyExpensesStats);
      if (statsStr != null &&
          statsStr.isNotEmpty &&
          _expenses.isNotEmpty &&
          _pendingExpenseDeletes.isEmpty) {
        _expenseStats = ExpenseStatsModel.fromJson(jsonDecode(statsStr) as Map<String, dynamic>);
      } else {
        _expenseStats = null;
      }
      notifyListeners();
    } catch (e) {
      debugPrint('[OfflineStore] Failed to load persisted expenses data: $e');
    }
  }

  /// Synchronize expenses with live backend API (GET /api/expense)
  Future<void> syncExpensesWithLiveDb({bool silent = false}) async {
    final token = AuthService.instance.token;
    if (token == null || token.isEmpty) return;
    if (_isExpensesSyncing) return;

    _isExpensesSyncing = true;
    _expensesSyncError = null;
    if (!silent) notifyListeners();

    try {
      // Retry any pending local expense deletions in parallel without blocking refresh
      if (_pendingExpenseDeletes.isNotEmpty) {
        final deletesCopy = List<String>.from(_pendingExpenseDeletes);
        Future.wait(
          deletesCopy.map((delId) async {
            try {
              await _apiService.deleteExpense(token: token, id: delId);
              _pendingExpenseDeletes.remove(delId);
            } catch (_) {}
          }),
        );
      }

      final res = await _apiService.getExpenses(token);
      final expenseData = res['expenseData'] as Map<String, dynamic>?;
      if (expenseData != null) {
        final rawExpenses = expenseData['expenses'] as List<dynamic>? ?? [];
        final parsed = rawExpenses
            .whereType<Map<String, dynamic>>()
            .map((e) => ExpenseItem.fromJson(e))
            .where((e) => !_pendingExpenseDeletes.contains(e.id))
            .toList();

        // Preserve local isSettled state so server latency never reverts settled items
        for (int i = 0; i < parsed.length; i++) {
          final local = _expenses.firstWhere((item) => item.id == parsed[i].id, orElse: () => parsed[i]);
          if (local.isSettled && !parsed[i].isSettled) {
            parsed[i] = parsed[i].copyWith(
              isSettled: true,
              status: 'Completed',
              payUsing: local.payUsing.isNotEmpty ? local.payUsing : parsed[i].payUsing,
            );
          }
        }

        // Preserve unsynced local-only transactions until pushed
        final localUnsynced = _expenses
            .where((e) => e.id.startsWith('local_') && !e.isSynced)
            .toList();

        _expenses.clear();
        _expenses.addAll(localUnsynced);
        _expenses.addAll(parsed);

        if (_pendingExpenseDeletes.isEmpty &&
            localUnsynced.isEmpty &&
            _expenses.isNotEmpty &&
            expenseData['stats'] != null) {
          _expenseStats = ExpenseStatsModel.fromJson(expenseData['stats'] as Map<String, dynamic>);
        } else {
          _expenseStats = null;
        }

        await _persistExpensesData();
        _lastExpensesSyncTime = DateTime.now();
      }
    } catch (e) {
      _expensesSyncError = e.toString();
      debugPrint('[OfflineStore] Failed to sync expenses with live API: $e');
    } finally {
      _isExpensesSyncing = false;
      notifyListeners();
    }
  }

  void toggleTodo(String id) {
    final index = _todos.indexWhere((t) => t.id == id);
    if (index != -1) {
      final current = _todos[index];
      _todos[index] = current.copyWith(
        isCompleted: !current.isCompleted,
        isSynced: false,
      );
      _persistNotesData();
      notifyListeners();
      syncNotesWithLiveDb(silent: true);
    }
  }

  void addTodo({
    required String title,
    required String dueDate,
    String tag = 'General',
    double? amount,
  }) {
    final newTodo = TodoItem(
      id: 'local_todo_${DateTime.now().millisecondsSinceEpoch}',
      title: title,
      dueDate: dueDate,
      tag: tag,
      amount: amount,
      isCompleted: false,
      isSynced: false,
      type: 'todo',
    );
    _todos.insert(0, newTodo);
    _persistNotesData();
    notifyListeners();
    syncNotesWithLiveDb(silent: true);
  }

  // ==========================================
  // MY NOTES CRUD OPERATIONS
  // ==========================================

  void addNote(TodoItem note) {
    _todos.insert(0, note);
    _persistNotesData();
    notifyListeners();
    syncNotesWithLiveDb(silent: true);
  }

  void updateNote(TodoItem note) {
    final index = _todos.indexWhere((t) => t.id == note.id);
    if (index != -1) {
      _todos[index] = note.copyWith(
        updatedAt: DateTime.now(),
        isSynced: false,
      );
      _persistNotesData();
      notifyListeners();
      syncNotesWithLiveDb(silent: true);
    }
  }

  void deleteNote(String id) {
    _todos.removeWhere((t) => t.id == id);
    _persistNotesData();
    notifyListeners();

    final token = AuthService.instance.token;
    if (token != null && token.isNotEmpty) {
      _apiService.deleteTodo(token: token, localId: id).catchError((_) {});
    }
  }

  void toggleNoteTask({
    required String noteId,
    required String sectionId,
    required String taskId,
  }) {
    final noteIdx = _todos.indexWhere((t) => t.id == noteId);
    if (noteIdx == -1) return;
    final note = _todos[noteIdx];

    final updatedSections = note.sections.map((sec) {
      if (sec.id != sectionId) return sec;
      final updatedTasks = sec.tasks.map((task) {
        if (task.id != taskId) return task;
        return task.copyWith(completed: !task.completed);
      }).toList();
      return sec.copyWith(tasks: updatedTasks);
    }).toList();

    final total = updatedSections.fold(0, (sum, s) => sum + s.tasks.length);
    final completed = updatedSections.fold(0, (sum, s) => sum + s.tasks.where((t) => t.completed).length);

    _todos[noteIdx] = note.copyWith(
      sections: updatedSections,
      isCompleted: total > 0 && completed == total,
      updatedAt: DateTime.now(),
      isSynced: false,
    );
    _persistNotesData();
    notifyListeners();
    syncNotesWithLiveDb(silent: true);
  }

  void addNoteSection({
    required String noteId,
    required String sectionTitle,
  }) {
    final noteIdx = _todos.indexWhere((t) => t.id == noteId);
    if (noteIdx == -1) return;
    final note = _todos[noteIdx];
    final newSection = NoteSection(
      id: 'sec_${DateTime.now().millisecondsSinceEpoch}',
      title: sectionTitle.trim().isEmpty ? 'New Section' : sectionTitle.trim(),
      tasks: [],
    );
    final updatedSections = List<NoteSection>.from(note.sections)..add(newSection);
    _todos[noteIdx] = note.copyWith(
      sections: updatedSections,
      updatedAt: DateTime.now(),
      isSynced: false,
    );
    _persistNotesData();
    notifyListeners();
    syncNotesWithLiveDb(silent: true);
  }

  void deleteNoteSection({
    required String noteId,
    required String sectionId,
  }) {
    final noteIdx = _todos.indexWhere((t) => t.id == noteId);
    if (noteIdx == -1) return;
    final note = _todos[noteIdx];
    final updatedSections = note.sections.where((s) => s.id != sectionId).toList();
    _todos[noteIdx] = note.copyWith(
      sections: updatedSections,
      updatedAt: DateTime.now(),
      isSynced: false,
    );
    _persistNotesData();
    notifyListeners();
    syncNotesWithLiveDb(silent: true);
  }

  void addNoteTaskLine({
    required String noteId,
    required String sectionId,
    required String taskText,
    String? time,
  }) {
    final noteIdx = _todos.indexWhere((t) => t.id == noteId);
    if (noteIdx == -1) return;
    final note = _todos[noteIdx];
    final newTask = NoteTask(
      id: 'task_${DateTime.now().millisecondsSinceEpoch}',
      text: taskText.trim(),
      time: time,
      completed: false,
    );
    final updatedSections = note.sections.map((s) {
      if (s.id != sectionId) return s;
      return s.copyWith(tasks: List<NoteTask>.from(s.tasks)..add(newTask));
    }).toList();

    _todos[noteIdx] = note.copyWith(
      sections: updatedSections,
      updatedAt: DateTime.now(),
      isSynced: false,
    );
    _persistNotesData();
    notifyListeners();
    syncNotesWithLiveDb(silent: true);
  }

  void deleteNoteTaskLine({
    required String noteId,
    required String sectionId,
    required String taskId,
  }) {
    final noteIdx = _todos.indexWhere((t) => t.id == noteId);
    if (noteIdx == -1) return;
    final note = _todos[noteIdx];
    final updatedSections = note.sections.map((s) {
      if (s.id != sectionId) return s;
      return s.copyWith(tasks: s.tasks.where((t) => t.id != taskId).toList());
    }).toList();

    _todos[noteIdx] = note.copyWith(
      sections: updatedSections,
      updatedAt: DateTime.now(),
      isSynced: false,
    );
    _persistNotesData();
    notifyListeners();
    syncNotesWithLiveDb(silent: true);
  }

  Future<void> _persistNotesData() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final notesJson = jsonEncode(_todos.map((e) => e.toJson()).toList());
      await prefs.setString(_keyNotesData, notesJson);
    } catch (e) {
      debugPrint('[OfflineStore] Failed to persist notes data: $e');
    }
  }

  Future<void> loadPersistedNotesData() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final notesStr = prefs.getString(_keyNotesData);
      if (notesStr != null) {
        final List<dynamic> list = jsonDecode(notesStr);
        final loadedNotes = list.map((e) => TodoItem.fromJson(e as Map<String, dynamic>)).toList();
        _todos.clear();
        _todos.addAll(loadedNotes);
        notifyListeners();
      }
    } catch (e) {
      debugPrint('[OfflineStore] Failed to load persisted notes data: $e');
    }
  }

  /// Synchronize notes with live backend API (POST /api/todos/sync)
  Future<void> syncNotesWithLiveDb({bool silent = false}) async {
    final token = AuthService.instance.token;
    if (token == null || token.isEmpty) return;
    if (_isNotesSyncing) return;

    _isNotesSyncing = true;
    _notesSyncError = null;
    if (!silent) notifyListeners();

    try {
      final payload = _todos.map((t) => t.toApiJson()).toList();
      final res = await _apiService.syncTodos(token: token, todos: payload);
      final serverTodos = res['allTodos'] as List<dynamic>? ?? [];

      if (serverTodos.isNotEmpty) {
        for (final item in serverTodos) {
          if (item is Map<String, dynamic>) {
            final parsed = TodoItem.fromApiJson(item);
            final idx = _todos.indexWhere((t) => t.id == parsed.id);
            if (idx != -1) {
              final existing = _todos[idx];
              final merged = existing.updatedAt.isAfter(parsed.updatedAt)
                  ? existing.copyWith(isSynced: true)
                  : parsed.copyWith(
                      tag: parsed.tag == 'General' && existing.tag.isNotEmpty ? existing.tag : parsed.tag,
                      day: (parsed.day == null || parsed.day!.isEmpty) ? existing.day : parsed.day,
                      dueDate: existing.dueDate.isNotEmpty ? existing.dueDate : parsed.dueDate,
                      audioUri: (parsed.audioUri == null || parsed.audioUri!.isEmpty) ? existing.audioUri : parsed.audioUri,
                      audioDuration: parsed.audioDuration ?? existing.audioDuration,
                    );
              _todos[idx] = merged;
            } else {
              _todos.add(parsed);
            }
          }
        }
      }

      _lastNotesSyncTime = DateTime.now();
      await _persistNotesData();
    } catch (e) {
      _notesSyncError = e.toString();
      debugPrint('[OfflineStore] Notes sync error (offline fallback preserved): $e');
    } finally {
      _isNotesSyncing = false;
      notifyListeners();
    }
  }

  void addVaultItem({
    required String title,
    required String username,
    required String password,
    required String group,
    String? website,
    String? notes,
    String? iconEmoji,
  }) {
    final newItem = VaultItem(
      id: 'local_vault_${DateTime.now().millisecondsSinceEpoch}',
      title: title,
      username: username,
      password: password,
      group: group,
      website: website,
      notes: notes,
      iconEmoji: iconEmoji,
      updatedAt: DateTime.now(),
      isSynced: false,
    );
    _vaultItems.insert(0, newItem);
    _persistVaultData();
    notifyListeners();

    // Background push to live db if authenticated
    _syncSinglePasswordToLiveDb(newItem);
  }

  Future<void> _syncSinglePasswordToLiveDb(VaultItem item) async {
    final token = AuthService.instance.token;
    if (token == null || token.isEmpty) return;

    try {
      final matchedCat = _vaultCategories.firstWhere(
        (c) => c.name.toLowerCase() == item.group.toLowerCase(),
        orElse: () => const VaultCategory(id: '', name: '', emoji: ''),
      );
      final groupId = matchedCat.serverId;

      final res = await _apiService.addVaultPassword(
        token: token,
        title: item.title,
        username: item.username,
        password: item.password,
        website: item.website,
        notes: item.notes,
        groupId: groupId,
      );
      final serverId = res['_id']?.toString() ?? res['id']?.toString();
      if (serverId != null) {
        final idx = _vaultItems.indexWhere((i) => i.id == item.id);
        if (idx != -1) {
          _vaultItems[idx] = _vaultItems[idx].copyWith(serverId: serverId, isSynced: true);
          _persistVaultData();
          notifyListeners();
        }
      }
    } catch (e) {
      debugPrint('[OfflineStore] Background addVaultPassword sync: $e');
    }
  }

  void deleteVaultItem(String id) {
    final index = _vaultItems.indexWhere((item) => item.id == id);
    if (index != -1) {
      final item = _vaultItems[index];
      if (item.serverId != null && item.serverId!.isNotEmpty) {
        _pendingVaultDeletes.add(item.serverId!);
      }
      _vaultItems.removeAt(index);
      _persistVaultData();
      notifyListeners();

      if (item.serverId != null) {
        _syncPasswordDeleteToLiveDb(item.serverId!);
      }
    }
  }

  Future<void> _syncPasswordDeleteToLiveDb(String serverId) async {
    final token = AuthService.instance.token;
    if (token == null || token.isEmpty) return;

    try {
      await _apiService.deleteVaultPassword(token: token, passwordId: serverId);
      _pendingVaultDeletes.remove(serverId);
      _persistVaultData();
    } catch (e) {
      debugPrint('[OfflineStore] Background deleteVaultPassword sync: $e');
    }
  }

  void updateVaultItem({
    required String id,
    required String title,
    required String username,
    required String password,
    required String group,
    String? website,
    String? notes,
    String? iconEmoji,
  }) {
    final index = _vaultItems.indexWhere((item) => item.id == id);
    if (index != -1) {
      final updated = _vaultItems[index].copyWith(
        title: title,
        username: username,
        password: password,
        group: group,
        website: website,
        notes: notes,
        iconEmoji: iconEmoji,
        updatedAt: DateTime.now(),
        isSynced: false,
      );
      _vaultItems[index] = updated;
      _persistVaultData();
      notifyListeners();

      // Background patch to live db if authenticated
      _syncPasswordUpdateToLiveDb(updated);
    }
  }

  Future<void> _syncPasswordUpdateToLiveDb(VaultItem item) async {
    final token = AuthService.instance.token;
    if (token == null || token.isEmpty || item.serverId == null) return;

    try {
      final matchedCat = _vaultCategories.firstWhere(
        (c) => c.name.toLowerCase() == item.group.toLowerCase(),
        orElse: () => const VaultCategory(id: '', name: '', emoji: ''),
      );

      await _apiService.updateVaultPassword(
        token: token,
        passwordId: item.serverId!,
        data: {
          'title': item.title,
          'username': item.username,
          'password': item.password,
          if (item.website != null) 'website': item.website,
          if (item.notes != null) 'notes': item.notes,
          if (matchedCat.serverId != null) 'groupId': matchedCat.serverId,
        },
      );
      final idx = _vaultItems.indexWhere((i) => i.id == item.id);
      if (idx != -1) {
        _vaultItems[idx] = _vaultItems[idx].copyWith(isSynced: true);
        _persistVaultData();
        notifyListeners();
      }
    } catch (e) {
      debugPrint('[OfflineStore] Background updateVaultPassword sync: $e');
    }
  }

  /// Full bi-directional synchronization between local offline vault and live MongoDB database
  Future<void> syncVaultWithLiveDb({bool silent = false}) async {
    final token = AuthService.instance.token;
    if (token == null || token.isEmpty) {
      return;
    }

    if (_isVaultSyncing) return;

    _isVaultSyncing = true;
    _vaultSyncError = null;
    if (!silent) notifyListeners();

    try {
      // 1. Flush pending local deletions to server
      final deletesCopy = List<String>.from(_pendingVaultDeletes);
      for (final delId in deletesCopy) {
        try {
          await _apiService.deleteVaultPassword(token: token, passwordId: delId);
          _pendingVaultDeletes.remove(delId);
        } catch (_) {}
      }

      // 2. Fetch live groups from server
      final liveGroups = await _apiService.getVaultGroups(token);
      for (final groupMap in liveGroups) {
        final cat = VaultCategory.fromApiJson(groupMap);
        final existingIdx = _vaultCategories.indexWhere(
          (c) => c.serverId == cat.serverId || c.name.toLowerCase() == cat.name.toLowerCase(),
        );
        if (existingIdx != -1) {
          _vaultCategories[existingIdx] = _vaultCategories[existingIdx].copyWith(
            serverId: cat.serverId,
            emoji: cat.emoji,
            isSynced: true,
          );
        } else {
          _vaultCategories.add(cat);
        }
      }

      // 3. Push unsynced categories to server
      for (var i = 0; i < _vaultCategories.length; i++) {
        final c = _vaultCategories[i];
        if (!c.isSynced || c.serverId == null) {
          try {
            final res = await _apiService.createVaultGroup(
              token: token,
              name: c.name,
              icon: c.emoji,
            );
            final sId = res['_id']?.toString() ?? res['id']?.toString();
            if (sId != null) {
              _vaultCategories[i] = c.copyWith(serverId: sId, isSynced: true);
            }
          } catch (_) {}
        }
      }

      // 4. Push unsynced passwords to server
      for (var i = 0; i < _vaultItems.length; i++) {
        final item = _vaultItems[i];
        if (!item.isSynced || item.serverId == null) {
          try {
            final matchedCat = _vaultCategories.firstWhere(
              (c) => c.name.toLowerCase() == item.group.toLowerCase(),
              orElse: () => const VaultCategory(id: '', name: '', emoji: ''),
            );
            final res = await _apiService.addVaultPassword(
              token: token,
              title: item.title,
              username: item.username,
              password: item.password,
              website: item.website,
              notes: item.notes,
              groupId: matchedCat.serverId,
            );
            final sId = res['_id']?.toString() ?? res['id']?.toString();
            if (sId != null) {
              _vaultItems[i] = item.copyWith(serverId: sId, isSynced: true);
            }
          } catch (_) {}
        }
      }

      // 5. Fetch live passwords from server
      final livePasswords = await _apiService.getVaultPasswords(token: token);
      for (final passMap in livePasswords) {
        final rawGroupId = passMap['group'] is Map
            ? passMap['group']['_id']?.toString() ?? passMap['group']['id']?.toString()
            : passMap['group']?.toString();

        final cat = _vaultCategories.firstWhere(
          (c) =>
              (rawGroupId != null && (c.serverId == rawGroupId || c.id == rawGroupId)) ||
              c.name.toLowerCase() == (passMap['group']?.toString() ?? '').toLowerCase(),
          orElse: () => _vaultCategories.isNotEmpty
              ? _vaultCategories.first
              : const VaultCategory(id: 'work', name: 'Work', emoji: '📁'),
        );

        final serverItem = VaultItem.fromApiJson(
          passMap,
          categories: _vaultCategories,
          defaultGroup: cat.name,
        );

        final resolvedGroup = cat.name;

        final existingIdx = _vaultItems.indexWhere(
          (item) => (item.serverId != null && item.serverId == serverItem.serverId) ||
              (item.title.toLowerCase() == serverItem.title.toLowerCase() &&
               item.username.toLowerCase() == serverItem.username.toLowerCase()),
        );
        if (existingIdx != -1) {
          _vaultItems[existingIdx] = serverItem.copyWith(
            id: _vaultItems[existingIdx].id,
            group: resolvedGroup,
            iconEmoji: cat.emoji,
          );
        } else {
          _vaultItems.add(serverItem.copyWith(
            group: resolvedGroup,
            iconEmoji: cat.emoji,
          ));
        }
      }

      _lastVaultSyncTime = DateTime.now();
      await _persistVaultData();
    } on ApiException catch (e) {
      _vaultSyncError = e.message;
      debugPrint('[OfflineStore] Vault sync API error (offline fallback preserved): $e');
    } catch (e) {
      _vaultSyncError = e.toString();
      debugPrint('[OfflineStore] Vault sync general error (offline fallback preserved): $e');
    } finally {
      _isVaultSyncing = false;
      notifyListeners();
    }
  }

  // Only used for testing purposes
  @visibleForTesting
  void seedTestData() {
    _expenses.clear();
    _todos.clear();
    _vaultItems.clear();
    _pendingExpenseDeletes.clear();
    _expenseStats = ExpenseStatsModel(
      netBalance: '10.0K',
      totalIncome: '10.0K',
      totalExpense: '300.00',
      totalBorrowed: '0.00',
      incomePercentage: '97.00',
      expensePercentage: '3.00',
      borrowedPercentage: '0',
    );

    _expenses.addAll([
      ExpenseItem(
        id: 'exp_ref_1',
        title: 'Repayment of 200.00 from 200.00',
        category: 'Repayment',
        amount: 200.0,
        date: DateTime(2026, 11, 14),
        type: 'Expense',
        payUsing: 'UPI',
        status: 'Completed',
        isSynced: true,
      ),
      ExpenseItem(
        id: 'exp_ref_2',
        title: 'Emi',
        category: 'EMI',
        amount: 0.0,
        date: DateTime(2026, 11, 14),
        type: 'Borrowed',
        lenderName: 'Slice',
        payUsing: 'Slice',
        status: 'Completed',
        isSynced: true,
      ),
      ExpenseItem(
        id: 'exp_ref_3',
        title: 'Salary',
        category: 'Salary',
        amount: 10000.0,
        date: DateTime(2026, 11, 13),
        type: 'Income',
        payUsing: 'IMPS',
        status: 'Completed',
        isSynced: true,
      ),
      ExpenseItem(
        id: 'exp_ref_4',
        title: 'Emi',
        category: 'Shopping',
        amount: 100.0,
        date: DateTime(2026, 11, 14),
        type: 'Expense',
        payUsing: 'UPI',
        status: 'Completed',
        isSynced: true,
      ),
      ExpenseItem(
        id: 'exp_5',
        title: 'Tata Power Electricity & Fiber Net',
        category: 'Utilities',
        amount: 3200.0,
        date: DateTime.now().subtract(const Duration(days: 2)),
        type: 'Expense',
        isSynced: true,
      ),
      ExpenseItem(
        id: 'exp_6',
        title: 'Apartment Maintenance & Piped Gas',
        category: 'Housing',
        amount: 4500.0,
        date: DateTime.now().subtract(const Duration(days: 5)),
        type: 'Expense',
        isSynced: true,
      ),
      ExpenseItem(
        id: 'exp_7',
        title: 'Swiggy Gourmet Dinner Split',
        category: 'Food & Drinks',
        amount: 680.0,
        date: DateTime.now().subtract(const Duration(days: 6)),
        type: 'Expense',
        isSynced: true,
      ),
      ExpenseItem(
        id: 'exp_8',
        title: 'Lunch Repayment - Amit',
        category: 'Personal Loan',
        amount: 750.0,
        date: DateTime.now().subtract(const Duration(days: 7)),
        type: 'Borrowed',
        notes: 'Settled via UPI.',
        isSynced: true,
      ),
    ]);

    _todos.addAll([
      TodoItem(
        id: 'note_upi_proj',
        title: 'Upi project',
        type: 'todo',
        date: '11/18/2026',
        day: 'Wednesday',
        dueDate: 'Due Today',
        tag: 'Development',
        sections: [
          NoteSection(
            id: 'sec_deploy',
            title: 'Live deployment',
            tasks: [
              NoteTask(id: 'task_1', text: 'Make test', time: '10:30 AM', completed: false),
              NoteTask(id: 'task_2', text: 'Merge in productuin', time: '12:00 PM', completed: false),
            ],
          ),
          NoteSection(
            id: 'sec_test',
            title: 'Test',
            tasks: [
              NoteTask(id: 'task_3', text: 'End-to-end UPI payment test', time: '03:15 PM', completed: true),
            ],
          ),
        ],
        isCompleted: false,
        isSynced: true,
      ),
      TodoItem(
        id: 'note_strategy',
        title: 'Project Architecture & Ideas',
        type: 'text',
        date: '11/17/2026',
        day: 'Tuesday',
        dueDate: 'Ongoing',
        tag: 'Architecture',
        body: 'Implemented zero-knowledge local client encryption with automated background sync. Ensure all endpoints support offline-first queues with last-write-wins conflict resolution.',
        isCompleted: false,
        isSynced: true,
      ),
      TodoItem(
        id: 'note_audio_1',
        title: 'Sprint Planning Voice Memo',
        type: 'audio',
        date: '11/16/2026',
        day: 'Monday',
        dueDate: 'Recorded',
        tag: 'Audio Memo',
        audioUri: 'voice_memo_sprint_01.m4a',
        audioDuration: 42,
        body: 'Audio memo: Finalize UPI transactions module, add live sync badge on top bar, and verify micro-animations for task checkboxes.',
        isCompleted: false,
        isSynced: true,
      ),
      TodoItem(
        id: 'todo_1',
        title: 'Pay HDFC Regalia Credit Card Bill',
        dueDate: 'Due Tomorrow',
        tag: 'High Priority',
        amount: 14200.0,
        isCompleted: false,
        isSynced: true,
      ),
      TodoItem(
        id: 'todo_2',
        title: 'Review Monthly SIP Mutual Fund Deductions',
        dueDate: 'Due Friday',
        tag: 'Investments',
        amount: 10000.0,
        isCompleted: false,
        isSynced: true,
      ),
      TodoItem(
        id: 'todo_3',
        title: 'File Quarterly GST / ITR Expense Invoices',
        dueDate: 'Due Nov 20',
        tag: 'Taxes',
        isCompleted: false,
        isSynced: true,
      ),
    ]);

    _vaultItems.addAll([
      VaultItem(
        id: 'vault_1',
        title: 'Facebook',
        username: 'facebook.com',
        password: 'Password@2026',
        group: 'Work',
        website: 'https://facebook.com',
        notes: 'Corporate marketing account',
        iconEmoji: 'briefcase',
        updatedAt: DateTime.now().subtract(const Duration(hours: 20)),
        isSynced: true,
      ),
      VaultItem(
        id: 'vault_2',
        title: 'HDFC NetBanking',
        username: 'hdfc_cust_9281',
        password: 'SecureBank#789',
        group: 'Financial',
        website: 'https://netbanking.hdfcbank.com',
        notes: 'Primary salary account',
        iconEmoji: 'credit-card',
        updatedAt: DateTime.now().subtract(const Duration(days: 2)),
        isSynced: true,
      ),
      VaultItem(
        id: 'vault_3',
        title: 'Netflix Premium',
        username: 'alex.morgan@gmail.com',
        password: 'FamilyWatch!55',
        group: 'Individual',
        website: 'https://netflix.com',
        notes: '4K UltraHD subscription',
        iconEmoji: 'tv',
        updatedAt: DateTime.now().subtract(const Duration(days: 3)),
        isSynced: true,
      ),
      VaultItem(
        id: 'vault_4',
        title: 'Zerodha Kite Trading',
        username: 'alex_kite_in',
        password: 'KiteEquity#99',
        group: 'Financial',
        website: 'https://kite.zerodha.com',
        iconEmoji: 'credit-card',
        updatedAt: DateTime.now().subtract(const Duration(days: 5)),
        isSynced: true,
      ),
    ]);
  }
}

