import 'package:sqflite_common/sqlite_api.dart';

import '../core/clock.dart';
import '../data/database.dart';
import 'accounts_service.dart';
import 'auth_service.dart';
import 'backup_service.dart';
import 'base.dart';
import 'booking_service.dart';
import 'cloud_backup_service.dart';
import 'customer_market_service.dart';
import 'customer_service.dart';
import 'dashboard_service.dart';
import 'inventory_service.dart';
import 'invoice_service.dart';
import 'job_service.dart';
import 'ledger_service.dart';
import 'license_service.dart';
import 'marketplace_service.dart';
import 'message_service.dart';
import 'payment_service.dart';
import 'purchase_service.dart';
import 'quotation_service.dart';
import 'report_service.dart';
import 'settings_service.dart';
import 'staff_service.dart';
import 'warranty_service.dart';

/// One place that wires every service to the same database and session.
class Services {
  final AppDatabase database;
  final DatabaseFactory factory;
  final AppContext ctx;
  late final SettingsService settings = SettingsService(ctx);
  late final AuthService auth = AuthService(ctx);
  late final LedgerService ledger = LedgerService(ctx);
  late final CustomerService customers = CustomerService(ctx, ledger);
  late final CategoryService categories = CategoryService(ctx);
  late final SupplierService suppliers = SupplierService(ctx, ledger);
  late final InventoryService inventory = InventoryService(ctx, ledger);
  late final PaymentService payments = PaymentService(ctx, ledger);
  late final WarrantyService warranty = WarrantyService(ctx);
  late final InvoiceService invoices = InvoiceService(ctx, ledger, inventory, payments, warranty);
  late final JobService jobs = JobService(ctx, ledger, inventory);
  late final QuotationService quotations = QuotationService(ctx, invoices, jobs);
  late final PurchaseService purchases = PurchaseService(ctx, ledger, inventory, payments);
  late final StaffService staff = StaffService(ctx, ledger, payments);
  late final AccountsService accounts = AccountsService(ctx, ledger, payments);
  late final BookingService bookings = BookingService(ctx);
  late final MessageService messages = MessageService(ctx);
  late final MarketplaceService marketplace = MarketplaceService(ctx, settings, customers, jobs);
  late final ReportService reports = ReportService(ctx, ledger);
  late final DashboardService dashboard = DashboardService(ctx, ledger, accounts, inventory, invoices);
  late final BackupService backup = BackupService(ctx, settings, factory, database.path);
  late final CloudBackupService cloudBackup = CloudBackupService(ctx, settings, marketplace, backup);
  late final CustomerMarketService customerMarket = CustomerMarketService(settings, marketplace);
  late final LicenseService license;

  Services(this.database, this.factory, {Clock? clock, required Future<String> Function() deviceCode,
      Map<String, String>? trustedKeys})
      : ctx = AppContext(database.db, clock: clock) {
    license = LicenseService(ctx, settings, deviceCode, trustedKeys: trustedKeys);
  }
}
