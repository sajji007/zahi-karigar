-- Zahi Karigar marketplace, schema v1 (Cloudflare D1 / SQLite).
-- Money columns end with _minor and hold integer paisa. Times are ISO UTC text.

CREATE TABLE users (
  id TEXT PRIMARY KEY,
  role TEXT NOT NULL CHECK (role IN ('customer','karigar','admin')),
  name TEXT NOT NULL,
  phone TEXT NOT NULL,
  password_hash TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active','blocked')),
  failed_attempts INTEGER NOT NULL DEFAULT 0,
  locked_until TEXT,
  last_login_at TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  UNIQUE (role, phone)
);

CREATE TABLE sessions (
  token_hash TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES users(id),
  created_at TEXT NOT NULL,
  expires_at TEXT NOT NULL
);
CREATE INDEX idx_sessions_user ON sessions(user_id);

CREATE TABLE categories (
  id TEXT PRIMARY KEY,
  name_en TEXT NOT NULL UNIQUE,
  name_ur TEXT,
  sort_order INTEGER NOT NULL DEFAULT 0,
  active INTEGER NOT NULL DEFAULT 1
);

CREATE TABLE areas (
  id TEXT PRIMARY KEY,
  city TEXT NOT NULL,
  name_en TEXT NOT NULL,
  name_ur TEXT,
  sort_order INTEGER NOT NULL DEFAULT 0,
  active INTEGER NOT NULL DEFAULT 1,
  UNIQUE (city, name_en)
);

CREATE TABLE karigar_profiles (
  user_id TEXT PRIMARY KEY REFERENCES users(id),
  business_name TEXT,
  bio TEXT,
  whatsapp TEXT,
  home_area_id TEXT REFERENCES areas(id),
  experience_years INTEGER NOT NULL DEFAULT 0,
  visit_fee_minor INTEGER NOT NULL DEFAULT 0,
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','approved','rejected','suspended')),
  verified INTEGER NOT NULL DEFAULT 0,
  available INTEGER NOT NULL DEFAULT 1,
  rating_sum INTEGER NOT NULL DEFAULT 0,
  rating_count INTEGER NOT NULL DEFAULT 0,
  jobs_done INTEGER NOT NULL DEFAULT 0,
  admin_note TEXT,
  approved_at TEXT,
  approved_by TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
CREATE INDEX idx_kp_status ON karigar_profiles(status, available);

CREATE TABLE karigar_categories (
  karigar_id TEXT NOT NULL REFERENCES users(id),
  category_id TEXT NOT NULL REFERENCES categories(id),
  PRIMARY KEY (karigar_id, category_id)
);
CREATE INDEX idx_kc_cat ON karigar_categories(category_id);

CREATE TABLE karigar_areas (
  karigar_id TEXT NOT NULL REFERENCES users(id),
  area_id TEXT NOT NULL REFERENCES areas(id),
  PRIMARY KEY (karigar_id, area_id)
);
CREATE INDEX idx_ka_area ON karigar_areas(area_id);

CREATE TABLE counters (name TEXT PRIMARY KEY, value INTEGER NOT NULL);
INSERT INTO counters (name, value) VALUES ('booking', 1000);

CREATE TABLE bookings (
  id TEXT PRIMARY KEY,
  booking_no TEXT NOT NULL UNIQUE,
  customer_id TEXT NOT NULL REFERENCES users(id),
  karigar_id TEXT NOT NULL REFERENCES users(id),
  category_id TEXT NOT NULL REFERENCES categories(id),
  area_id TEXT NOT NULL REFERENCES areas(id),
  address TEXT NOT NULL,
  problem TEXT NOT NULL,
  preferred_time TEXT,
  customer_offer_minor INTEGER,
  karigar_quote_minor INTEGER,
  agreed_minor INTEGER,
  final_minor INTEGER,
  commission_bp INTEGER NOT NULL DEFAULT 0,
  commission_minor INTEGER NOT NULL DEFAULT 0,
  status TEXT NOT NULL DEFAULT 'requested' CHECK (status IN
    ('requested','quoted','confirmed','in_progress','completed','cancelled','rejected','expired')),
  cancel_reason TEXT,
  cancelled_by TEXT,
  local_job_ref TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  confirmed_at TEXT,
  completed_at TEXT
);
CREATE INDEX idx_b_customer ON bookings(customer_id, status);
CREATE INDEX idx_b_karigar ON bookings(karigar_id, status);
CREATE INDEX idx_b_status ON bookings(status, updated_at);

CREATE TABLE booking_events (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  booking_id TEXT NOT NULL REFERENCES bookings(id),
  at TEXT NOT NULL,
  actor_id TEXT,
  action TEXT NOT NULL,
  from_status TEXT,
  to_status TEXT,
  amount_minor INTEGER,
  note TEXT
);
CREATE INDEX idx_be_booking ON booking_events(booking_id);

CREATE TABLE booking_messages (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  booking_id TEXT NOT NULL REFERENCES bookings(id),
  sender_id TEXT NOT NULL REFERENCES users(id),
  body TEXT NOT NULL,
  at TEXT NOT NULL
);
CREATE INDEX idx_bm_booking ON booking_messages(booking_id);

CREATE TABLE reviews (
  booking_id TEXT PRIMARY KEY REFERENCES bookings(id),
  customer_id TEXT NOT NULL REFERENCES users(id),
  karigar_id TEXT NOT NULL REFERENCES users(id),
  stars INTEGER NOT NULL CHECK (stars BETWEEN 1 AND 5),
  comment TEXT,
  hidden INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL
);
CREATE INDEX idx_r_karigar ON reviews(karigar_id, hidden);

CREATE TABLE complaints (
  id TEXT PRIMARY KEY,
  booking_id TEXT NOT NULL REFERENCES bookings(id),
  by_user_id TEXT NOT NULL REFERENCES users(id),
  against_user_id TEXT NOT NULL REFERENCES users(id),
  body TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'open' CHECK (status IN ('open','resolved')),
  admin_note TEXT,
  created_at TEXT NOT NULL,
  resolved_at TEXT,
  resolved_by TEXT
);
CREATE INDEX idx_c_status ON complaints(status);

CREATE TABLE commission_payments (
  id TEXT PRIMARY KEY,
  karigar_id TEXT NOT NULL REFERENCES users(id),
  amount_minor INTEGER NOT NULL CHECK (amount_minor > 0),
  note TEXT,
  recorded_by TEXT NOT NULL,
  at TEXT NOT NULL
);
CREATE INDEX idx_cp_karigar ON commission_payments(karigar_id);

CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT NOT NULL);
INSERT INTO settings (key, value) VALUES
  ('commission_bp', '0'),
  ('max_open_bookings', '5'),
  ('request_expiry_hours', '72'),
  ('support_whatsapp', '');

CREATE TABLE audit_log (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  at TEXT NOT NULL,
  user_id TEXT,
  action TEXT NOT NULL,
  entity TEXT,
  entity_id TEXT,
  details TEXT
);
CREATE INDEX idx_audit_at ON audit_log(at);
