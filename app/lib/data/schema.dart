/// Database schema. Each entry in [migrations] upgrades the schema by one
/// version. Never edit a released migration; append a new one.
///
/// Conventions:
///  * Primary keys are UUID text (stable for future cloud sync).
///  * Money columns end with `_minor` and hold integer paisa.
///  * Quantity columns end with `_milli` and hold integer thousandths.
///  * Business dates are 'yyyy-MM-dd' in Asia/Karachi; timestamps are ISO UTC.
const List<List<String>> migrations = [
  // ---------------- v1 ----------------
  [
    '''CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT)''',
    '''CREATE TABLE sequences (name TEXT PRIMARY KEY, prefix TEXT NOT NULL, next_value INTEGER NOT NULL)''',
    '''CREATE TABLE app_versions (id INTEGER PRIMARY KEY AUTOINCREMENT, app_version TEXT NOT NULL,
        schema_version INTEGER NOT NULL, installed_at TEXT NOT NULL, note TEXT)''',

    // ---- Users, roles, permissions ----
    '''CREATE TABLE roles (id TEXT PRIMARY KEY, code TEXT UNIQUE, name TEXT NOT NULL,
        is_system INTEGER NOT NULL DEFAULT 0, created_at TEXT NOT NULL)''',
    '''CREATE TABLE role_permissions (role_id TEXT NOT NULL REFERENCES roles(id),
        permission TEXT NOT NULL, PRIMARY KEY (role_id, permission))''',
    '''CREATE TABLE users (id TEXT PRIMARY KEY, username TEXT NOT NULL UNIQUE COLLATE NOCASE,
        display_name TEXT NOT NULL, password_hash TEXT NOT NULL, pin_hash TEXT,
        role_id TEXT NOT NULL REFERENCES roles(id), staff_id TEXT,
        active INTEGER NOT NULL DEFAULT 1, failed_attempts INTEGER NOT NULL DEFAULT 0,
        locked_until TEXT, last_login_at TEXT, created_at TEXT NOT NULL, updated_at TEXT NOT NULL)''',
    '''CREATE TABLE user_permission_overrides (user_id TEXT NOT NULL REFERENCES users(id),
        permission TEXT NOT NULL, allowed INTEGER NOT NULL, PRIMARY KEY (user_id, permission))''',
    '''CREATE TABLE audit_log (id INTEGER PRIMARY KEY AUTOINCREMENT, at TEXT NOT NULL,
        user_id TEXT, user_name TEXT, action TEXT NOT NULL, entity TEXT, entity_id TEXT, details TEXT)''',
    'CREATE INDEX idx_audit_at ON audit_log(at)',

    // ---- Categories ----
    '''CREATE TABLE service_categories (id TEXT PRIMARY KEY, parent_id TEXT REFERENCES service_categories(id),
        name_en TEXT NOT NULL, name_ur TEXT, active INTEGER NOT NULL DEFAULT 1,
        sort_order INTEGER NOT NULL DEFAULT 0, created_at TEXT NOT NULL, updated_at TEXT NOT NULL)''',

    // ---- Customers ----
    '''CREATE TABLE customers (id TEXT PRIMARY KEY, code TEXT NOT NULL UNIQUE, name TEXT NOT NULL,
        phone TEXT, phone_norm TEXT, whatsapp TEXT, customer_type TEXT NOT NULL DEFAULT 'home',
        notes TEXT, archived INTEGER NOT NULL DEFAULT 0, created_at TEXT NOT NULL, updated_at TEXT NOT NULL)''',
    'CREATE INDEX idx_customers_phone ON customers(phone_norm)',
    'CREATE INDEX idx_customers_name ON customers(name)',
    '''CREATE TABLE customer_addresses (id TEXT PRIMARY KEY, customer_id TEXT NOT NULL REFERENCES customers(id),
        label TEXT, address TEXT NOT NULL, city TEXT, is_default INTEGER NOT NULL DEFAULT 0, created_at TEXT NOT NULL)''',

    // ---- Suppliers ----
    '''CREATE TABLE suppliers (id TEXT PRIMARY KEY, code TEXT NOT NULL UNIQUE, name TEXT NOT NULL,
        contact_person TEXT, phone TEXT, whatsapp TEXT, address TEXT, city TEXT, notes TEXT,
        archived INTEGER NOT NULL DEFAULT 0, created_at TEXT NOT NULL, updated_at TEXT NOT NULL)''',

    // ---- Staff ----
    '''CREATE TABLE staff (id TEXT PRIMARY KEY, code TEXT NOT NULL UNIQUE, name TEXT NOT NULL,
        phone TEXT, specialization TEXT, joining_date TEXT, monthly_salary_minor INTEGER NOT NULL DEFAULT 0,
        commission_type TEXT NOT NULL DEFAULT 'none', commission_value INTEGER NOT NULL DEFAULT 0,
        status TEXT NOT NULL DEFAULT 'active', notes TEXT, created_at TEXT NOT NULL, updated_at TEXT NOT NULL)''',
    '''CREATE TABLE attendance (id TEXT PRIMARY KEY, staff_id TEXT NOT NULL REFERENCES staff(id),
        date TEXT NOT NULL, status TEXT NOT NULL, note TEXT, marked_by TEXT, created_at TEXT NOT NULL,
        UNIQUE(staff_id, date))''',
    '''CREATE TABLE salary_payments (id TEXT PRIMARY KEY, staff_id TEXT NOT NULL REFERENCES staff(id),
        kind TEXT NOT NULL, period TEXT, date TEXT NOT NULL, gross_minor INTEGER NOT NULL DEFAULT 0,
        commission_minor INTEGER NOT NULL DEFAULT 0, advance_deducted_minor INTEGER NOT NULL DEFAULT 0,
        net_minor INTEGER NOT NULL, account_id TEXT NOT NULL, journal_id TEXT, note TEXT,
        voided INTEGER NOT NULL DEFAULT 0, created_by TEXT, created_at TEXT NOT NULL)''',

    // ---- Chart of accounts and double-entry journal ----
    '''CREATE TABLE ledger_accounts (id TEXT PRIMARY KEY, code TEXT NOT NULL UNIQUE, name TEXT NOT NULL,
        name_ur TEXT, kind TEXT NOT NULL CHECK (kind IN ('asset','liability','equity','income','expense')),
        subtype TEXT NOT NULL DEFAULT 'general', is_system INTEGER NOT NULL DEFAULT 0,
        active INTEGER NOT NULL DEFAULT 1, created_at TEXT NOT NULL)''',
    '''CREATE TABLE journal_entries (id TEXT PRIMARY KEY, entry_no TEXT NOT NULL UNIQUE, date TEXT NOT NULL,
        source_type TEXT NOT NULL, source_id TEXT, memo TEXT, reverses_id TEXT, reversed_by_id TEXT,
        idempotency_key TEXT UNIQUE, created_by TEXT, created_at TEXT NOT NULL)''',
    'CREATE INDEX idx_journal_date ON journal_entries(date)',
    'CREATE INDEX idx_journal_source ON journal_entries(source_type, source_id)',
    '''CREATE TABLE journal_lines (id INTEGER PRIMARY KEY AUTOINCREMENT,
        entry_id TEXT NOT NULL REFERENCES journal_entries(id), account_id TEXT NOT NULL REFERENCES ledger_accounts(id),
        party_type TEXT, party_id TEXT,
        debit_minor INTEGER NOT NULL DEFAULT 0 CHECK (debit_minor >= 0),
        credit_minor INTEGER NOT NULL DEFAULT 0 CHECK (credit_minor >= 0), memo TEXT)''',
    'CREATE INDEX idx_lines_account ON journal_lines(account_id)',
    'CREATE INDEX idx_lines_party ON journal_lines(party_type, party_id)',
    'CREATE INDEX idx_lines_entry ON journal_lines(entry_id)',
    '''CREATE TABLE daily_closings (id TEXT PRIMARY KEY, date TEXT NOT NULL, account_id TEXT NOT NULL,
        system_balance_minor INTEGER NOT NULL, counted_minor INTEGER NOT NULL, difference_minor INTEGER NOT NULL,
        journal_id TEXT, closed_by TEXT, created_at TEXT NOT NULL, UNIQUE(date, account_id))''',

    // ---- Inventory ----
    '''CREATE TABLE items (id TEXT PRIMARY KEY, sku TEXT UNIQUE, barcode TEXT, name TEXT NOT NULL,
        unit TEXT NOT NULL DEFAULT 'pcs', category TEXT, purchase_price_minor INTEGER NOT NULL DEFAULT 0,
        sale_price_minor INTEGER NOT NULL DEFAULT 0, avg_cost_minor INTEGER NOT NULL DEFAULT 0,
        qty_milli INTEGER NOT NULL DEFAULT 0, min_qty_milli INTEGER NOT NULL DEFAULT 0,
        supplier_id TEXT REFERENCES suppliers(id), warranty_days INTEGER NOT NULL DEFAULT 0,
        active INTEGER NOT NULL DEFAULT 1, created_at TEXT NOT NULL, updated_at TEXT NOT NULL)''',
    'CREATE INDEX idx_items_barcode ON items(barcode)',
    '''CREATE TABLE stock_movements (id TEXT PRIMARY KEY, item_id TEXT NOT NULL REFERENCES items(id),
        date TEXT NOT NULL, type TEXT NOT NULL, qty_milli INTEGER NOT NULL, unit_cost_minor INTEGER NOT NULL,
        balance_after_milli INTEGER NOT NULL, ref_type TEXT, ref_id TEXT, reverses_id TEXT, note TEXT,
        created_by TEXT, created_at TEXT NOT NULL)''',
    'CREATE INDEX idx_moves_item ON stock_movements(item_id)',
    'CREATE INDEX idx_moves_ref ON stock_movements(ref_type, ref_id)',

    // ---- Purchases ----
    '''CREATE TABLE purchases (id TEXT PRIMARY KEY, purchase_no TEXT NOT NULL UNIQUE, supplier_id TEXT NOT NULL REFERENCES suppliers(id),
        kind TEXT NOT NULL DEFAULT 'purchase', supplier_invoice_no TEXT, date TEXT NOT NULL,
        total_minor INTEGER NOT NULL, status TEXT NOT NULL DEFAULT 'posted', original_id TEXT,
        journal_id TEXT, note TEXT, idempotency_key TEXT UNIQUE, created_by TEXT, created_at TEXT NOT NULL)''',
    '''CREATE TABLE purchase_items (id TEXT PRIMARY KEY, purchase_id TEXT NOT NULL REFERENCES purchases(id),
        item_id TEXT NOT NULL REFERENCES items(id), qty_milli INTEGER NOT NULL, unit_cost_minor INTEGER NOT NULL,
        total_minor INTEGER NOT NULL)''',

    // ---- Equipment and jobs ----
    '''CREATE TABLE equipment (id TEXT PRIMARY KEY, customer_id TEXT NOT NULL REFERENCES customers(id),
        name TEXT NOT NULL, brand TEXT, model TEXT, serial_no TEXT, install_date TEXT,
        service_interval_days INTEGER, next_service_date TEXT, notes TEXT,
        created_at TEXT NOT NULL, updated_at TEXT NOT NULL)''',
    '''CREATE TABLE jobs (id TEXT PRIMARY KEY, job_no TEXT NOT NULL UNIQUE, customer_id TEXT NOT NULL REFERENCES customers(id),
        category_id TEXT, service_type TEXT, job_type TEXT NOT NULL DEFAULT 'visit',
        address_id TEXT, location_text TEXT, equipment_id TEXT REFERENCES equipment(id),
        equipment_name TEXT, brand TEXT, model TEXT, serial_no TEXT,
        reported_fault TEXT, inspection_notes TEXT, required_work TEXT, customer_instructions TEXT,
        estimated_minor INTEGER NOT NULL DEFAULT 0, labour_minor INTEGER NOT NULL DEFAULT 0,
        transport_minor INTEGER NOT NULL DEFAULT 0, discount_minor INTEGER NOT NULL DEFAULT 0,
        technician_id TEXT REFERENCES staff(id), status TEXT NOT NULL DEFAULT 'new',
        priority TEXT NOT NULL DEFAULT 'normal',
        booking_date TEXT NOT NULL, scheduled_at TEXT, expected_date TEXT, completed_date TEXT, delivered_date TEXT,
        warranty_days INTEGER NOT NULL DEFAULT 0, quotation_id TEXT, invoice_id TEXT, repeat_of_job_id TEXT,
        warranty_claim_id TEXT, cancel_reason TEXT, created_by TEXT, created_at TEXT NOT NULL, updated_at TEXT NOT NULL)''',
    'CREATE INDEX idx_jobs_status ON jobs(status)',
    'CREATE INDEX idx_jobs_customer ON jobs(customer_id)',
    'CREATE INDEX idx_jobs_tech ON jobs(technician_id)',
    '''CREATE TABLE job_status_history (id INTEGER PRIMARY KEY AUTOINCREMENT, job_id TEXT NOT NULL REFERENCES jobs(id),
        from_status TEXT, to_status TEXT NOT NULL, at TEXT NOT NULL, user_id TEXT, note TEXT)''',
    '''CREATE TABLE job_parts (id TEXT PRIMARY KEY, job_id TEXT NOT NULL REFERENCES jobs(id),
        item_id TEXT REFERENCES items(id), description TEXT NOT NULL, qty_milli INTEGER NOT NULL,
        unit_price_minor INTEGER NOT NULL, unit_cost_minor INTEGER NOT NULL DEFAULT 0,
        status TEXT NOT NULL DEFAULT 'issued', issued_at TEXT NOT NULL, returned_at TEXT,
        warranty_days INTEGER NOT NULL DEFAULT 0)''',
    '''CREATE TABLE job_photos (id TEXT PRIMARY KEY, job_id TEXT NOT NULL REFERENCES jobs(id),
        kind TEXT NOT NULL, file_path TEXT NOT NULL, caption TEXT, created_at TEXT NOT NULL)''',

    // ---- Bookings ----
    '''CREATE TABLE appointments (id TEXT PRIMARY KEY, job_id TEXT REFERENCES jobs(id), customer_id TEXT REFERENCES customers(id),
        technician_id TEXT REFERENCES staff(id), title TEXT NOT NULL, start_at TEXT NOT NULL, end_at TEXT NOT NULL,
        location TEXT, status TEXT NOT NULL DEFAULT 'scheduled', reminder_minutes INTEGER NOT NULL DEFAULT 60,
        notes TEXT, created_at TEXT NOT NULL, updated_at TEXT NOT NULL)''',
    'CREATE INDEX idx_appt_start ON appointments(start_at)',

    // ---- Quotations ----
    '''CREATE TABLE quotations (id TEXT PRIMARY KEY, quote_no TEXT NOT NULL UNIQUE, customer_id TEXT NOT NULL REFERENCES customers(id),
        job_id TEXT, category_id TEXT, service_details TEXT, date TEXT NOT NULL, valid_until TEXT NOT NULL,
        subtotal_minor INTEGER NOT NULL DEFAULT 0, discount_minor INTEGER NOT NULL DEFAULT 0,
        tax_bp INTEGER NOT NULL DEFAULT 0, tax_minor INTEGER NOT NULL DEFAULT 0, total_minor INTEGER NOT NULL DEFAULT 0,
        terms TEXT, status TEXT NOT NULL DEFAULT 'draft', approved_by TEXT, approved_at TEXT, approval_note TEXT,
        converted_job_id TEXT, converted_invoice_id TEXT, created_by TEXT, created_at TEXT NOT NULL, updated_at TEXT NOT NULL)''',
    '''CREATE TABLE quotation_items (id TEXT PRIMARY KEY, quotation_id TEXT NOT NULL REFERENCES quotations(id),
        kind TEXT NOT NULL, item_id TEXT, description TEXT NOT NULL, qty_milli INTEGER NOT NULL,
        unit_price_minor INTEGER NOT NULL, total_minor INTEGER NOT NULL, sort_order INTEGER NOT NULL DEFAULT 0)''',

    // ---- Invoices, credit notes, payments ----
    '''CREATE TABLE invoices (id TEXT PRIMARY KEY, invoice_no TEXT NOT NULL UNIQUE, doc_type TEXT NOT NULL DEFAULT 'invoice',
        customer_id TEXT NOT NULL REFERENCES customers(id), job_id TEXT, quotation_id TEXT, original_invoice_id TEXT,
        date TEXT NOT NULL, due_date TEXT, subtotal_minor INTEGER NOT NULL, discount_minor INTEGER NOT NULL DEFAULT 0,
        tax_bp INTEGER NOT NULL DEFAULT 0, tax_minor INTEGER NOT NULL DEFAULT 0, total_minor INTEGER NOT NULL,
        paid_minor INTEGER NOT NULL DEFAULT 0, credited_minor INTEGER NOT NULL DEFAULT 0,
        status TEXT NOT NULL DEFAULT 'issued', notes TEXT, journal_id TEXT, cogs_journal_id TEXT,
        void_reason TEXT, created_by TEXT, created_at TEXT NOT NULL, updated_at TEXT NOT NULL)''',
    'CREATE INDEX idx_invoices_customer ON invoices(customer_id)',
    'CREATE INDEX idx_invoices_date ON invoices(date)',
    '''CREATE TABLE invoice_items (id TEXT PRIMARY KEY, invoice_id TEXT NOT NULL REFERENCES invoices(id),
        kind TEXT NOT NULL, item_id TEXT, job_part_id TEXT, description TEXT NOT NULL, qty_milli INTEGER NOT NULL,
        unit_price_minor INTEGER NOT NULL, unit_cost_minor INTEGER NOT NULL DEFAULT 0, total_minor INTEGER NOT NULL,
        returns_stock INTEGER NOT NULL DEFAULT 0, warranty_days INTEGER NOT NULL DEFAULT 0, sort_order INTEGER NOT NULL DEFAULT 0)''',
    '''CREATE TABLE payments (id TEXT PRIMARY KEY, receipt_no TEXT NOT NULL UNIQUE, direction TEXT NOT NULL,
        party_type TEXT NOT NULL, party_id TEXT NOT NULL, account_id TEXT NOT NULL REFERENCES ledger_accounts(id),
        amount_minor INTEGER NOT NULL CHECK (amount_minor > 0), method TEXT NOT NULL, reference TEXT,
        date TEXT NOT NULL, invoice_id TEXT, job_id TEXT, purchase_id TEXT, kind TEXT NOT NULL DEFAULT 'payment',
        journal_id TEXT, idempotency_key TEXT UNIQUE, voided INTEGER NOT NULL DEFAULT 0, void_reason TEXT,
        note TEXT, created_by TEXT, created_at TEXT NOT NULL)''',
    'CREATE INDEX idx_payments_party ON payments(party_type, party_id)',
    'CREATE INDEX idx_payments_invoice ON payments(invoice_id)',

    // ---- Warranty ----
    '''CREATE TABLE warranties (id TEXT PRIMARY KEY, customer_id TEXT NOT NULL REFERENCES customers(id),
        job_id TEXT, invoice_id TEXT, equipment_id TEXT, kind TEXT NOT NULL, description TEXT NOT NULL,
        start_date TEXT NOT NULL, end_date TEXT NOT NULL, status TEXT NOT NULL DEFAULT 'active',
        certificate_no TEXT UNIQUE, created_at TEXT NOT NULL)''',
    '''CREATE TABLE warranty_claims (id TEXT PRIMARY KEY, warranty_id TEXT NOT NULL REFERENCES warranties(id),
        date TEXT NOT NULL, issue TEXT NOT NULL, resolution TEXT, status TEXT NOT NULL DEFAULT 'open',
        job_id TEXT, created_by TEXT, created_at TEXT NOT NULL)''',

    // ---- Messaging ----
    '''CREATE TABLE message_templates (key TEXT NOT NULL, lang TEXT NOT NULL, body TEXT NOT NULL,
        updated_at TEXT NOT NULL, PRIMARY KEY (key, lang))''',
    '''CREATE TABLE message_log (id TEXT PRIMARY KEY, template_key TEXT, customer_id TEXT, phone TEXT,
        body TEXT NOT NULL, channel TEXT NOT NULL, created_by TEXT, created_at TEXT NOT NULL)''',

    // ---- Backup and license bookkeeping ----
    '''CREATE TABLE backup_history (id TEXT PRIMARY KEY, at TEXT NOT NULL, kind TEXT NOT NULL, destination TEXT NOT NULL,
        file_name TEXT, size_bytes INTEGER, sha256 TEXT, status TEXT NOT NULL, message TEXT)''',
    '''CREATE TABLE license_events (id INTEGER PRIMARY KEY AUTOINCREMENT, at TEXT NOT NULL, event TEXT NOT NULL, details TEXT)''',
  ],
];

int get latestSchemaVersion => migrations.length;
