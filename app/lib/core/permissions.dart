/// Every permission the business logic checks. Keys are stored in the DB,
/// so never rename an existing key; add new ones instead.
class Perm {
  Perm._();
  static const customersView = 'customers.view';
  static const customersCreate = 'customers.create';
  static const customersEdit = 'customers.edit';
  static const customersArchive = 'customers.archive';

  static const jobsView = 'jobs.view';
  static const jobsCreate = 'jobs.create';
  static const jobsEdit = 'jobs.edit';
  static const jobsCancel = 'jobs.cancel';
  static const jobsAssign = 'jobs.assign';
  static const jobsViewOthers = 'jobs.view_all';

  static const quotationsView = 'quotations.view';
  static const quotationsManage = 'quotations.manage';
  static const quotationsApprove = 'quotations.approve';

  static const invoicesView = 'invoices.view';
  static const invoicesCreate = 'invoices.create';
  static const invoicesVoid = 'invoices.void';
  static const paymentsReceive = 'payments.receive';
  static const paymentsRefund = 'payments.refund';
  static const paymentsVoid = 'payments.void';

  static const financeView = 'finance.view';
  static const financeManage = 'finance.manage';
  static const expensesCreate = 'expenses.create';
  static const dailyClose = 'finance.daily_close';
  static const backdatedEntry = 'finance.backdate';

  static const inventoryView = 'inventory.view';
  static const inventoryManage = 'inventory.manage';
  static const inventoryAdjust = 'inventory.adjust';
  static const inventoryAllowNegative = 'inventory.allow_negative';
  static const viewCostPrices = 'inventory.view_cost';

  static const suppliersView = 'suppliers.view';
  static const suppliersManage = 'suppliers.manage';
  static const purchasesManage = 'purchases.manage';

  static const staffView = 'staff.view';
  static const staffManage = 'staff.manage';
  static const payrollManage = 'staff.payroll';
  static const attendanceMark = 'staff.attendance';

  static const usersManage = 'users.manage';
  static const rolesManage = 'roles.manage';

  static const warrantyManage = 'warranty.manage';
  static const bookingsManage = 'bookings.manage';

  static const reportsView = 'reports.view';
  static const reportsFinancial = 'reports.financial';
  static const print = 'print';
  static const export = 'export';
  static const backup = 'backup.create';
  static const restore = 'backup.restore';
  static const settings = 'settings.manage';
  static const license = 'license.manage';
  static const auditView = 'audit.view';

  static const all = <String>[
    customersView, customersCreate, customersEdit, customersArchive,
    jobsView, jobsCreate, jobsEdit, jobsCancel, jobsAssign, jobsViewOthers,
    quotationsView, quotationsManage, quotationsApprove,
    invoicesView, invoicesCreate, invoicesVoid, paymentsReceive, paymentsRefund, paymentsVoid,
    financeView, financeManage, expensesCreate, dailyClose, backdatedEntry,
    inventoryView, inventoryManage, inventoryAdjust, inventoryAllowNegative, viewCostPrices,
    suppliersView, suppliersManage, purchasesManage,
    staffView, staffManage, payrollManage, attendanceMark,
    usersManage, rolesManage, warrantyManage, bookingsManage,
    reportsView, reportsFinancial, print, export, backup, restore, settings, license, auditView,
  ];

  /// Default permission sets for the built-in roles.
  static Map<String, Set<String>> defaults() {
    final owner = all.toSet();
    final manager = all.toSet()
      ..removeAll([usersManage, rolesManage, restore, license, inventoryAllowNegative, backdatedEntry]);
    final accountant = {
      customersView, invoicesView, invoicesCreate, paymentsReceive, paymentsRefund,
      financeView, financeManage, expensesCreate, dailyClose,
      suppliersView, suppliersManage, purchasesManage, inventoryView, viewCostPrices,
      staffView, payrollManage, reportsView, reportsFinancial, print, export, backup,
      jobsView, jobsViewOthers, quotationsView,
    };
    final receptionist = {
      customersView, customersCreate, customersEdit,
      jobsView, jobsCreate, jobsEdit, jobsAssign, jobsViewOthers,
      quotationsView, quotationsManage, invoicesView, invoicesCreate, paymentsReceive,
      bookingsManage, warrantyManage, inventoryView, print, reportsView,
    };
    final technician = {customersView, jobsView, jobsEdit, inventoryView, attendanceMark, print};
    return {
      'owner': owner,
      'manager': manager,
      'accountant': accountant,
      'receptionist': receptionist,
      'technician': technician,
    };
  }
}
