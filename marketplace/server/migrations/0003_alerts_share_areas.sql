-- Zahi Karigar marketplace, schema v3: requests for new areas, and faster look-ups for alerts.

CREATE TABLE area_requests (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES users(id),
  city TEXT NOT NULL,
  name TEXT NOT NULL,
  note TEXT,
  status TEXT NOT NULL DEFAULT 'open' CHECK (status IN ('open','added','dismissed')),
  area_id TEXT REFERENCES areas(id),
  admin_note TEXT,
  created_at TEXT NOT NULL,
  resolved_at TEXT,
  resolved_by TEXT
);
CREATE INDEX idx_ar_status ON area_requests(status, created_at);
CREATE INDEX idx_ar_user ON area_requests(user_id);

CREATE INDEX idx_be_at ON booking_events(at);
CREATE INDEX idx_bm_at ON booking_messages(at);
