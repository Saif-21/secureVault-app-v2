import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:app/src/data/offline_store.dart';

String _formatExpenseDate(DateTime d) {
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${d.day.toString().padLeft(2, '0')} ${months[(d.month - 1) % 12]} ${d.year}';
}

class AddTransactionScreen extends StatefulWidget {
  const AddTransactionScreen({super.key});

  @override
  State<AddTransactionScreen> createState() => _AddTransactionScreenState();
}

class _AddTransactionScreenState extends State<AddTransactionScreen> {
  String _selectedType = 'Expense'; // 'Expense', 'Income', 'Borrowed'
  final TextEditingController _amountController = TextEditingController();
  final TextEditingController _descController = TextEditingController();
  final TextEditingController _lenderController = TextEditingController();
  final TextEditingController _notesController = TextEditingController();

  String _selectedPayUsing = 'UPI';
  String _selectedCategory = 'Food';
  String _selectedBorrowedFor = 'Self';
  String _selectedStatus = 'Completed';
  DateTime _selectedDate = DateTime.now();

  bool _isSubmitting = false;
  String? _errorMessage;

  static const List<String> _payUsingOptions = [
    'Cash',
    'UPI',
    'Google Pay',
    'PhonePe',
    'Paytm',
    'Amazon Pay',
    'MobiKwik',
    'PayPal',
    'IMPS',
    'Credit Card',
    'Debit Card',
    'Other',
  ];

  static const List<String> _categoryOptions = [
    'Salary',
    'Food',
    'Transport',
    'Shopping',
    'Entertainment',
    'Health',
    'Education',
    'Bills',
    'Groceries',
    'Travel',
    'Other',
  ];

  static const List<String> _borrowedForOptions = [
    'Self',
    'Friend',
    'Family',
    'Others',
  ];

  static const List<String> _statusOptions = [
    'Completed',
    'Pending',
    'Failed',
  ];

  @override
  void dispose() {
    _amountController.dispose();
    _descController.dispose();
    _lenderController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  void _resetForm() {
    HapticFeedback.lightImpact();
    setState(() {
      _selectedType = 'Expense';
      _amountController.clear();
      _descController.clear();
      _lenderController.clear();
      _notesController.clear();
      _selectedPayUsing = 'UPI';
      _selectedCategory = 'Food';
      _selectedBorrowedFor = 'Self';
      _selectedStatus = 'Completed';
      _selectedDate = DateTime.now();
      _errorMessage = null;
    });
  }

  Future<void> _pickDate() async {
    HapticFeedback.lightImpact();
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (picked != null) {
      setState(() => _selectedDate = picked);
    }
  }

  Future<void> _submitTransaction() async {
    final amountText = _amountController.text.trim().replaceAll(',', '');
    final amount = double.tryParse(amountText) ?? 0.0;
    final description = _descController.text.trim();

    if (amount <= 0) {
      setState(() => _errorMessage = 'Please enter a valid amount greater than ₹0');
      return;
    }
    if (description.isEmpty) {
      setState(() => _errorMessage = 'Please enter a transaction description');
      return;
    }
    if (_selectedType == 'Borrowed' && _lenderController.text.trim().isEmpty) {
      setState(() => _errorMessage = 'Please enter the lender name');
      return;
    }

    setState(() {
      _errorMessage = null;
      _isSubmitting = true;
    });
    HapticFeedback.mediumImpact();

    try {
      await OfflineStore.instance.addExpense(
        title: description,
        amount: amount,
        type: _selectedType,
        category: _selectedType == 'Borrowed' ? 'Borrowed' : _selectedCategory,
        payUsing: _selectedType == 'Borrowed' ? (_lenderController.text.trim()) : _selectedPayUsing,
        status: _selectedStatus,
        lenderName: _selectedType == 'Borrowed' ? _lenderController.text.trim() : null,
        borrowedType: _selectedType == 'Borrowed' ? _selectedBorrowedFor : 'Self',
        date: _selectedDate,
        notes: _notesController.text.trim().isEmpty ? null : _notesController.text.trim(),
      );

      if (mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('$_selectedType transaction added successfully!'),
            backgroundColor: _getTypeColor(_selectedType),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      setState(() {
        _isSubmitting = false;
        _errorMessage = e.toString();
      });
    }
  }

  Color _getTypeColor(String type) {
    switch (type.toLowerCase()) {
      case 'expense':
        return const Color(0xFFEF4444);
      case 'income':
        return const Color(0xFF10B981);
      case 'borrowed':
        return const Color(0xFFF59E0B);
      default:
        return const Color(0xFF6366F1);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final typeColor = _getTypeColor(_selectedType);
    final cardBorder = isDark ? const Color(0xFF2E323B) : const Color(0xFFE2E8F0);
    final fieldBg = isDark ? const Color(0xFF181A20) : const Color(0xFFFFFFFF);

    return Scaffold(
      backgroundColor: theme.colors.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: Icon(FLucideIcons.arrowLeft, color: theme.colors.foreground),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Add Transaction',
              style: TextStyle(
                fontSize: 16.5,
                fontWeight: FontWeight.w700,
                color: theme.colors.foreground,
              ),
            ),
            const SizedBox(height: 1),
            Text(
              'Record a new transaction',
              style: TextStyle(
                fontSize: 11.5,
                color: theme.colors.mutedForeground,
              ),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 14),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4.5),
              decoration: BoxDecoration(
                color: typeColor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: typeColor.withValues(alpha: 0.3)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _selectedType == 'Expense'
                        ? FLucideIcons.arrowUp
                        : _selectedType == 'Income'
                            ? FLucideIcons.arrowDown
                            : FLucideIcons.arrowLeftRight,
                    size: 13,
                    color: typeColor,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    _selectedType,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: typeColor,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. TRANSACTION TYPE *
              Text(
                'TRANSACTION TYPE *',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.5,
                  color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: _buildTypeButton(
                      type: 'Expense',
                      label: '↑ Expense',
                      color: const Color(0xFFEF4444),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _buildTypeButton(
                      type: 'Income',
                      label: '↓ Income',
                      color: const Color(0xFF10B981),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _buildTypeButton(
                      type: 'Borrowed',
                      label: '⇄ Borrowed',
                      color: const Color(0xFFF59E0B),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),

              // 2. AMOUNT
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                decoration: BoxDecoration(
                  color: fieldBg,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: cardBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'AMOUNT',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.5,
                        color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Text(
                          '₹ ',
                          style: TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.w800,
                            color: typeColor,
                          ),
                        ),
                        Expanded(
                          child: TextField(
                            controller: _amountController,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            inputFormatters: [
                              FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
                            ],
                            style: TextStyle(
                              fontSize: 26,
                              fontWeight: FontWeight.w800,
                              color: theme.colors.foreground,
                              letterSpacing: -0.4,
                            ),
                            decoration: InputDecoration(
                              hintText: '0.00',
                              hintStyle: TextStyle(
                                fontSize: 26,
                                fontWeight: FontWeight.w800,
                                color: theme.colors.mutedForeground.withValues(alpha: 0.6),
                              ),
                              border: InputBorder.none,
                              isDense: true,
                              contentPadding: EdgeInsets.zero,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Container(
                      height: 2,
                      decoration: BoxDecoration(
                        color: typeColor.withValues(alpha: 0.8),
                        borderRadius: BorderRadius.circular(1),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),

              // 3. DESCRIPTION *
              _buildSectionHeader('DESCRIPTION *'),
              const SizedBox(height: 6),
              Container(
                decoration: BoxDecoration(
                  color: fieldBg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: cardBorder),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                child: TextField(
                  controller: _descController,
                  style: TextStyle(fontSize: 14, color: theme.colors.foreground),
                  decoration: const InputDecoration(
                    hintText: 'e.g. Lunch, Salary, EMI...',
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              ),
              const SizedBox(height: 18),

              // 4. CONDITIONAL FIELDS: PAY USING / CATEGORY vs LENDER / BORROWED FOR
              if (_selectedType == 'Borrowed') ...[
                // LENDER NAME *
                _buildSectionHeader('LENDER NAME *'),
                const SizedBox(height: 6),
                Container(
                  decoration: BoxDecoration(
                    color: fieldBg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: cardBorder),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                  child: TextField(
                    controller: _lenderController,
                    style: TextStyle(fontSize: 14, color: theme.colors.foreground),
                    decoration: const InputDecoration(
                      hintText: 'Who lent you the money?',
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                ),
                const SizedBox(height: 18),

                // BORROWED FOR
                _buildSectionHeader('BORROWED FOR'),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: _borrowedForOptions.map((item) {
                    final isSelected = _selectedBorrowedFor == item;
                    return _buildSelectPill(
                      label: item,
                      isSelected: isSelected,
                      selectedColor: theme.colors.primary,
                      onTap: () => setState(() => _selectedBorrowedFor = item),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 18),
              ] else ...[
                // PAY USING *
                _buildSectionHeader('PAY USING *'),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: _payUsingOptions.map((item) {
                    final isSelected = _selectedPayUsing == item;
                    return _buildSelectPill(
                      label: item,
                      isSelected: isSelected,
                      selectedColor: theme.colors.primary,
                      onTap: () => setState(() => _selectedPayUsing = item),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 18),

                // CATEGORY *
                _buildSectionHeader('CATEGORY *'),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: _categoryOptions.map((item) {
                    final isSelected = _selectedCategory == item;
                    return _buildSelectPill(
                      label: item,
                      isSelected: isSelected,
                      selectedColor: theme.colors.primary,
                      onTap: () => setState(() => _selectedCategory = item),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 18),
              ],

              // 5. STATUS
              _buildSectionHeader('STATUS'),
              const SizedBox(height: 8),
              Row(
                children: _statusOptions.map((item) {
                  final isSelected = _selectedStatus == item;
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: _buildSelectPill(
                      label: item,
                      isSelected: isSelected,
                      selectedColor: theme.colors.primary,
                      onTap: () => setState(() => _selectedStatus = item),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 18),

              // 6. DATE *
              _buildSectionHeader('DATE *'),
              const SizedBox(height: 6),
              InkWell(
                onTap: _pickDate,
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                  decoration: BoxDecoration(
                    color: fieldBg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: cardBorder),
                  ),
                  child: Row(
                    children: [
                      Icon(FLucideIcons.calendar, size: 16, color: theme.colors.mutedForeground),
                      const SizedBox(width: 10),
                      Text(
                        _formatExpenseDate(_selectedDate),
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: theme.colors.foreground,
                        ),
                      ),
                      const Spacer(),
                      Icon(FLucideIcons.chevronRight, size: 16, color: theme.colors.mutedForeground),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 18),

              // 7. NOTES
              _buildSectionHeader('NOTES'),
              const SizedBox(height: 6),
              Container(
                decoration: BoxDecoration(
                  color: fieldBg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: cardBorder),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                child: TextField(
                  controller: _notesController,
                  maxLines: 3,
                  style: TextStyle(fontSize: 13.5, color: theme.colors.foreground),
                  decoration: const InputDecoration(
                    hintText: 'Optional notes...',
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              ),
              const SizedBox(height: 12),

              if (_errorMessage != null) ...[
                Text(
                  _errorMessage!,
                  style: TextStyle(color: theme.colors.destructive, fontSize: 12, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 12),
              ],
              const SizedBox(height: 16),

              // 8. BOTTOM ACTION BUTTONS: RESET & ADD TRANSACTION
              Row(
                children: [
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: theme.colors.foreground,
                      side: BorderSide(color: cardBorder),
                      backgroundColor: fieldBg,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    ),
                    icon: const Icon(FLucideIcons.rotateCcw, size: 14),
                    label: const Text('Reset', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                    onPressed: _resetForm,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: typeColor,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        elevation: 0,
                      ),
                      icon: _isSubmitting
                          ? const SizedBox.shrink()
                          : const Icon(FLucideIcons.check, size: 16, color: Colors.white),
                      label: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 180),
                        child: _isSubmitting
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white),
                              )
                            : const Text(
                                'Add Transaction',
                                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                              ),
                      ),
                      onPressed: _isSubmitting ? null : _submitTransaction,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSectionHeader(String text) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Text(
      text,
      style: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.5,
        color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
      ),
    );
  }

  Widget _buildTypeButton({
    required String type,
    required String label,
    required Color color,
  }) {
    final isSelected = _selectedType == type;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() => _selectedType = type);
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 11),
        decoration: BoxDecoration(
          color: isSelected ? color : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isSelected ? color : color.withValues(alpha: 0.4),
            width: isSelected ? 1.5 : 1.0,
          ),
        ),
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: isSelected ? Colors.white : color,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSelectPill({
    required String label,
    required bool isSelected,
    required Color selectedColor,
    required VoidCallback onTap,
  }) {
    final theme = context.theme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBorder = isDark ? const Color(0xFF2E323B) : const Color(0xFFE2E8F0);
    final fieldBg = isDark ? const Color(0xFF181A20) : const Color(0xFFFFFFFF);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: isSelected ? selectedColor : fieldBg,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected ? selectedColor : cardBorder,
            width: 1.0,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
            color: isSelected ? theme.colors.primaryForeground : theme.colors.foreground,
          ),
        ),
      ),
    );
  }
}
