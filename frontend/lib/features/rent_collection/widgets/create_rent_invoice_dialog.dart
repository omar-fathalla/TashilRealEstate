import 'package:flutter/material.dart';
import 'package:tashil_real_estate/core/design_system/buttons/tashil_buttons.dart';
import 'package:tashil_real_estate/core/design_system/empty_state/tashil_empty_state.dart';
import 'package:tashil_real_estate/core/design_system/menus/tashil_menus.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/country_controller.dart';
import 'package:tashil_real_estate/core/utils/responsive_layout.dart';
import 'package:tashil_real_estate/core/design_system/motion/tashil_motion.dart';
import 'package:tashil_real_estate/core/services/user_profile_service.dart';
import 'package:tashil_real_estate/features/owner_portal/services/property_lifecycle_service.dart';
import 'package:tashil_real_estate/features/portfolio/models/portfolio_models.dart';
import 'package:tashil_real_estate/features/rent_collection/models/rent_invoice_model.dart';
import 'package:tashil_real_estate/features/rent_collection/services/rent_collection_service.dart';

/// A unit the user can invoice. Every value comes from a real lease or property; what the record
/// does not hold stays empty for the user to fill in, it is never made up (TAQ-538).
class _RegisteredUnitOption {
  final String id;
  final String propertyId;
  final String title;
  final String supportingText;
  final String unitNumber;
  final String buildingName;
  final String district;
  final String contractNumber;
  final double baseRent;
  final String tenantName;
  final String tenantPhone;

  /// The payout details written in the lease, or null to use the signed-in owner's profile.
  final OwnerPayoutInfo? leasePayout;

  const _RegisteredUnitOption({
    required this.id,
    required this.propertyId,
    required this.title,
    required this.supportingText,
    this.unitNumber = '',
    this.buildingName = '',
    this.district = '',
    this.contractNumber = '',
    required this.baseRent,
    this.tenantName = '',
    this.tenantPhone = '',
    this.leasePayout,
  });
}

class CreateRentInvoiceDialog extends StatefulWidget {
  /// The signed-in manager's leases. Null when the screen has no server data: the units then come
  /// from the local properties.
  final List<PortfolioLease>? leases;

  const CreateRentInvoiceDialog({super.key, this.leases});

  static Future<void> show(BuildContext context, {List<PortfolioLease>? leases}) {
    return TashilTransitions.showM3Dialog(
      context: context,
      barrierDismissible: true,
      builder: (_) => CreateRentInvoiceDialog(leases: leases),
    );
  }

  @override
  State<CreateRentInvoiceDialog> createState() => _CreateRentInvoiceDialogState();
}

class _CreateRentInvoiceDialogState extends State<CreateRentInvoiceDialog> {
  final _formKey = GlobalKey<FormState>();
  final _service = RentCollectionService();

  late final List<_RegisteredUnitOption> _unitOptions;
  String _selectedUnitId = '';

  late final TextEditingController _unitTitleCtrl;
  late final TextEditingController _unitNumberCtrl;
  late final TextEditingController _buildingNameCtrl;
  late final TextEditingController _districtCtrl;
  late final TextEditingController _tenantNameCtrl;
  late final TextEditingController _tenantPhoneCtrl;
  late final TextEditingController _tenantEmailCtrl;
  late final TextEditingController _tenantIdCtrl;
  late final TextEditingController _baseRentCtrl;
  late final TextEditingController _penaltyRateCtrl;
  late final TextEditingController _contractNumberCtrl;

  DateTime _dueDate = DateTime.now().add(const Duration(days: 5));
  int _graceDays = 5;

  List<_RegisteredUnitOption> _buildUnitOptions(String countryCode) {
    final leases = widget.leases;
    if (leases != null) {
      return [
        for (final lease in leases)
          if (lease.isActive && lease.countryCode == countryCode)
            _RegisteredUnitOption(
              id: lease.id,
              propertyId: lease.propertyId,
              title: lease.propertyTitle.isNotEmpty ? lease.propertyTitle : lease.id,
              supportingText: lease.tenantName,
              contractNumber: lease.id,
              baseRent: lease.monthlyRent,
              tenantName: lease.tenantName,
              tenantPhone: lease.tenantPhone,
              leasePayout: OwnerPayoutInfo(
                name: '',
                bankName: lease.payoutBankName,
                iban: lease.payoutIban,
                accountNumber: '',
              ),
            ),
      ];
    }
    return [
      for (final p in PropertyLifecycleService().propertiesNotifier.value)
        if (p.isOccupied && p.countryCode == countryCode)
          _RegisteredUnitOption(
            id: p.id,
            propertyId: p.id,
            title: p.getTitle('ar').isNotEmpty ? p.getTitle('ar') : p.getTitle('en'),
            supportingText: '${p.buildingName} - ${p.unitNumber} (${p.getLocation('ar')})',
            unitNumber: p.unitNumber,
            buildingName: p.buildingName,
            district: p.getLocation('ar'),
            baseRent: p.pricePerMonth,
            tenantName: p.tenantName ?? '',
            tenantPhone: p.tenantPhone ?? '',
          ),
    ];
  }

  static String _rentText(double rent) {
    if (rent <= 0) return '';
    return rent == rent.roundToDouble() ? rent.toStringAsFixed(0) : rent.toStringAsFixed(2);
  }

  /// The signed-in owner's own payout details; what the profile does not hold stays empty.
  static OwnerPayoutInfo _profilePayout() {
    final profile = UserProfileService().profileNotifier.value;
    return OwnerPayoutInfo(
      name: profile.hasFullName ? profile.fullName : '',
      bankName: profile.bankName,
      iban: profile.iban,
      accountNumber: profile.bankAccountNumber,
    );
  }

  void _fillFrom(_RegisteredUnitOption unit) {
    _selectedUnitId = unit.id;
    _unitTitleCtrl.text = unit.title;
    _unitNumberCtrl.text = unit.unitNumber;
    _buildingNameCtrl.text = unit.buildingName;
    _districtCtrl.text = unit.district;
    _contractNumberCtrl.text = unit.contractNumber;
    _baseRentCtrl.text = _rentText(unit.baseRent);
    _penaltyRateCtrl.text = '0';
    _tenantNameCtrl.text = unit.tenantName;
    _tenantPhoneCtrl.text = unit.tenantPhone;
    _tenantEmailCtrl.clear();
    _tenantIdCtrl.clear();
  }

  void _onSelectUnit(String unitId) {
    setState(() => _fillFrom(_unitOptions.firstWhere((u) => u.id == unitId)));
  }

  @override
  void initState() {
    super.initState();
    _unitTitleCtrl = TextEditingController();
    _unitNumberCtrl = TextEditingController();
    _buildingNameCtrl = TextEditingController();
    _districtCtrl = TextEditingController();
    _tenantNameCtrl = TextEditingController();
    _tenantPhoneCtrl = TextEditingController();
    _tenantEmailCtrl = TextEditingController();
    _tenantIdCtrl = TextEditingController();
    _baseRentCtrl = TextEditingController();
    _penaltyRateCtrl = TextEditingController();
    _contractNumberCtrl = TextEditingController();
    _unitOptions = _buildUnitOptions(CountryController.isUAE ? 'AE' : 'EG');
    if (_unitOptions.isNotEmpty) _fillFrom(_unitOptions.first);
  }

  @override
  void dispose() {
    _unitTitleCtrl.dispose();
    _unitNumberCtrl.dispose();
    _buildingNameCtrl.dispose();
    _districtCtrl.dispose();
    _tenantNameCtrl.dispose();
    _tenantPhoneCtrl.dispose();
    _tenantEmailCtrl.dispose();
    _tenantIdCtrl.dispose();
    _baseRentCtrl.dispose();
    _penaltyRateCtrl.dispose();
    _contractNumberCtrl.dispose();
    super.dispose();
  }

  void _submitInvoice() {
    if (!_formKey.currentState!.validate()) return;

    final isUAE = CountryController.isUAE;
    final now = DateTime.now();
    final randomSuffix = (1000 + (now.millisecondsSinceEpoch % 9000)).toString();
    final prefix = isUAE ? 'INV-AE-2026' : 'INV-EG-2026';
    final invId = 'inv_${isUAE ? "ae" : "eg"}_$randomSuffix';
    final invNumber = '$prefix-$randomSuffix';

    // The validators let only a positive rent and an empty or non-negative penalty through.
    final baseAmount = double.parse(_baseRentCtrl.text.trim());
    final penaltyRate = double.tryParse(_penaltyRateCtrl.text.trim()) ?? 0;

    final selectedUnit = _unitOptions.firstWhere((u) => u.id == _selectedUnitId);

    final newInvoice = RentInvoiceModel(
      id: invId,
      invoiceNumber: invNumber,
      contractNumber: _contractNumberCtrl.text.trim(),
      countryCode: isUAE ? 'AE' : 'EG',
      unitTitle: _unitTitleCtrl.text.trim(),
      unitNumber: _unitNumberCtrl.text.trim(),
      buildingName: _buildingNameCtrl.text.trim(),
      district: _districtCtrl.text.trim(),
      propertyId: selectedUnit.propertyId,
      monthKey: '${_dueDate.year}-${_dueDate.month.toString().padLeft(2, '0')}',
      tenant: TenantInfo(
        name: _tenantNameCtrl.text.trim(),
        phone: _tenantPhoneCtrl.text.trim(),
        email: _tenantEmailCtrl.text.trim(),
        idNumber: _tenantIdCtrl.text.trim(),
      ),
      owner: selectedUnit.leasePayout ?? _profilePayout(),
      baseAmount: baseAmount,
      dueDate: _dueDate,
      gracePeriodDays: _graceDays,
      dailyPenaltyRate: penaltyRate,
      status: 'due_soon',
      platformFeePercent: 1.5,
      payoutStatus: 'pending',
    );

    _service.addInvoice(newInvoice);

    final theme = Theme.of(context);
    Navigator.of(context).pop();

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(AppLocalizations.of(context).tr('invoiceCreatedSuccess')),
        backgroundColor: theme.colorScheme.primary,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final isMobile = ResponsiveLayout.isMobile(context);
    final isUAE = CountryController.isUAE;
    final currency = isUAE ? loc.tr('currency_ae') : loc.tr('currency_eg');

    return Dialog(
      backgroundColor: theme.colorScheme.surface,
      insetPadding: EdgeInsets.symmetric(
        horizontal: isMobile ? 12 : 36,
        vertical: isMobile ? 16 : 28,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720, maxHeight: 780),
        child: Padding(
          padding: EdgeInsets.all(isMobile ? 18 : 28),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Header
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.primaryContainer,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(
                              Icons.receipt_long_rounded,
                              color: theme.colorScheme.onPrimaryContainer,
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  loc.tr('createNewRentInvoice'),
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16,
                                    color: theme.colorScheme.onSurface,
                                  ),
                                ),
                                Text(
                                  loc.tr('issueElectronicTaxInvoiceDesc'),
                                  style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    TashilIconButton.close(
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
                Divider(height: 24, color: theme.colorScheme.outlineVariant),

                // Form Fields (Scrollable)
                Expanded(
                  child: _unitOptions.isEmpty
                      ? SingleChildScrollView(
                          child: TashilEmptyState(
                            icon: Icons.apartment_rounded,
                            title: loc.tr('invoiceNoUnitsTitle'),
                            message: loc.tr('invoiceNoUnitsMessage'),
                          ),
                        )
                      : SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Section 1: Property Unit & Contract Info
                        _buildSectionHeader(loc.tr('unitAndContractInfo'), Icons.apartment_rounded),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              flex: 2,
                              child: TashilDropdownMenu<String>(
                                value: _selectedUnitId,
                                labelText: loc.tr('propertyTitle'),
                                prefixIcon: Icons.apartment_rounded,
                                items: _unitOptions.map((unit) {
                                  return TashilDropdownMenuItem<String>(
                                    value: unit.id,
                                    label: unit.title,
                                    supportingText: unit.supportingText,
                                    icon: Icons.apartment_rounded,
                                  );
                                }).toList(),
                                onChanged: (val) {
                                  if (val != null) {
                                    _onSelectUnit(val);
                                  }
                                },
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _buildTextField(
                                controller: _contractNumberCtrl,
                                label: loc.tr('contractNumber'),
                                isNumber: true,
                                validator: (v) => v!.trim().isEmpty ? loc.tr('requiredField') : null,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: _buildTextField(
                                controller: _unitNumberCtrl,
                                label: loc.tr('unitNumber'),
                                isNumber: true,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _buildTextField(
                                controller: _buildingNameCtrl,
                                label: loc.tr('buildingName'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _buildTextField(
                                controller: _districtCtrl,
                                label: loc.tr('district'),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),

                        // Section 2: Tenant Details
                        _buildSectionHeader(loc.tr('tenantDetailsTitle'), Icons.person_rounded),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: _buildTextField(
                                controller: _tenantNameCtrl,
                                label: loc.tr('tenantFullName'),
                                validator: (v) => v!.trim().isEmpty ? loc.tr('requiredField') : null,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _buildTextField(
                                controller: _tenantPhoneCtrl,
                                label: loc.tr('tenantPhoneNumber'),
                                isPhone: true,
                                keyboardType: TextInputType.phone,
                                validator: (v) => v!.trim().isEmpty ? loc.tr('requiredField') : null,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: _buildTextField(
                                controller: _tenantEmailCtrl,
                                label: loc.tr('tenantEmail'),
                                isEmail: true,
                                keyboardType: TextInputType.emailAddress,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _buildTextField(
                                controller: _tenantIdCtrl,
                                label: isUAE ? 'Emirates ID' : 'الرقم القومي',
                                isNumber: true,
                                keyboardType: TextInputType.number,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),

                        // Section 3: Financials & Due Dates
                        _buildSectionHeader(loc.tr('financialTermsTitle'), Icons.payments_rounded),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: _buildTextField(
                                controller: _baseRentCtrl,
                                label: '${loc.tr('monthlyRentAmount')} ($currency)',
                                keyboardType: TextInputType.number,
                                validator: (v) {
                                  final amount = double.tryParse(v!.trim());
                                  return amount != null && amount.isFinite && amount > 0 ? null : loc.tr('invoiceAmountInvalid');
                                },
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _buildTextField(
                                controller: _penaltyRateCtrl,
                                label: '${loc.tr('dailyPenaltyRate')} ($currency/${loc.tr('day')})',
                                keyboardType: TextInputType.number,
                                validator: (v) {
                                  if (v!.trim().isEmpty) return null;
                                  final amount = double.tryParse(v.trim());
                                  return amount != null && amount.isFinite && amount >= 0 ? null : loc.tr('invoiceAmountInvalid');
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),

                        // Due Date & Grace Period Row
                        Row(
                          children: [
                            Expanded(
                              child: InkWell(
                                onTap: () async {
                                  final picked = await showDatePicker(
                                    context: context,
                                    initialDate: _dueDate,
                                    firstDate: DateTime.now().subtract(const Duration(days: 30)),
                                    lastDate: DateTime.now().add(const Duration(days: 365)),
                                  );
                                  if (picked != null) {
                                    setState(() => _dueDate = picked);
                                  }
                                },
                                borderRadius: BorderRadius.circular(10),
                                child: Container(
                                  height: 52,
                                  padding: const EdgeInsets.symmetric(horizontal: 14),
                                  decoration: BoxDecoration(
                                    border: Border.all(color: theme.colorScheme.outlineVariant),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Column(
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(loc.tr('dueDate'), style: TextStyle(fontSize: 10, color: theme.colorScheme.onSurfaceVariant)),
                                          const SizedBox(height: 2),
                                          Text(
                                            '${_dueDate.year}-${_dueDate.month.toString().padLeft(2, '0')}-${_dueDate.day.toString().padLeft(2, '0')}',
                                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: theme.colorScheme.onSurface),
                                          ),
                                        ],
                                      ),
                                      Icon(Icons.calendar_today_rounded, size: 18, color: theme.colorScheme.primary),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: TashilDropdownMenu<int>(
                                value: _graceDays,
                                labelText: loc.tr('gracePeriod'),
                                prefixIcon: Icons.timelapse_rounded,
                                items: [
                                  TashilDropdownMenuItem<int>(
                                    value: 0,
                                    label: loc.tr('gracePeriodZero'),
                                    icon: Icons.timer_off_outlined,
                                  ),
                                  TashilDropdownMenuItem<int>(
                                    value: 3,
                                    label: loc.tr('gracePeriodOption').replaceAll('{days}', '3'),
                                    icon: Icons.hourglass_top_rounded,
                                  ),
                                  TashilDropdownMenuItem<int>(
                                    value: 5,
                                    label: loc.tr('gracePeriodOption').replaceAll('{days}', '5'),
                                    icon: Icons.hourglass_top_rounded,
                                  ),
                                  TashilDropdownMenuItem<int>(
                                    value: 7,
                                    label: loc.tr('gracePeriodOption').replaceAll('{days}', '7'),
                                    icon: Icons.hourglass_top_rounded,
                                  ),
                                  TashilDropdownMenuItem<int>(
                                    value: 10,
                                    label: loc.tr('gracePeriodOption').replaceAll('{days}', '10'),
                                    icon: Icons.hourglass_top_rounded,
                                  ),
                                  TashilDropdownMenuItem<int>(
                                    value: 14,
                                    label: loc.tr('gracePeriodOption').replaceAll('{days}', '14'),
                                    icon: Icons.hourglass_top_rounded,
                                  ),
                                ],
                                onChanged: (v) {
                                  if (v != null) setState(() => _graceDays = v);
                                },
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                if (_unitOptions.isNotEmpty) ...[
                  const SizedBox(height: 16),

                  // Submit Button
                  TashilButton(
                    onPressed: _submitInvoice,
                    icon: Icons.verified_outlined,
                    label: loc.tr('issueAndSendInvoiceBtn'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSectionHeader(String title, IconData icon) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Icon(icon, size: 16, color: theme.colorScheme.primary),
        const SizedBox(width: 6),
        Text(
          title,
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: theme.colorScheme.onSurface),
        ),
      ],
    );
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required String label,
    TextInputType keyboardType = TextInputType.text,
    bool isNumber = false,
    bool isPhone = false,
    bool isEmail = false,
    String? Function(String?)? validator,
  }) {
    final theme = Theme.of(context);
    final isLtr = isNumber ||
        isPhone ||
        isEmail ||
        keyboardType == TextInputType.number ||
        keyboardType == TextInputType.phone ||
        keyboardType == TextInputType.emailAddress;
    return TextFormField(
      controller: controller,
      keyboardType: keyboardType,
      validator: validator,
      textDirection: isLtr ? TextDirection.ltr : null,
      textAlign: isLtr ? TextAlign.left : TextAlign.start,
      style: TextStyle(
        fontSize: 13,
        color: theme.colorScheme.onSurface,
        fontWeight: isLtr ? FontWeight.w600 : FontWeight.normal,
      ),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
      ),
    );
  }
}
