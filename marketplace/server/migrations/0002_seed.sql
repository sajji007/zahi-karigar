-- Starting categories (same 23 as the Zahi Karigar app) and the first area.
INSERT INTO categories (id, name_en, name_ur, sort_order) VALUES
  ('cat-electrician', 'Electrician', 'الیکٹریشن', 1),
  ('cat-plumber', 'Plumber', 'پلمبر', 2),
  ('cat-ac-technician', 'AC Technician', 'اے سی ٹیکنیشن', 3),
  ('cat-refrigerator-technician', 'Refrigerator Technician', 'فریج ٹیکنیشن', 4),
  ('cat-solar-technician', 'Solar Technician', 'سولر ٹیکنیشن', 5),
  ('cat-auto-mechanic', 'Auto Mechanic', 'آٹو مکینک', 6),
  ('cat-motorcycle-mechanic', 'Motorcycle Mechanic', 'موٹر سائیکل مکینک', 7),
  ('cat-carpenter', 'Carpenter', 'کارپینٹر', 8),
  ('cat-painter', 'Painter', 'پینٹر', 9),
  ('cat-welder', 'Welder', 'ویلڈر', 10),
  ('cat-mobile-repair', 'Mobile Repair', 'موبائل ریپئر', 11),
  ('cat-computer-repair', 'Computer Repair', 'کمپیوٹر ریپئر', 12),
  ('cat-cctv-technician', 'CCTV Technician', 'سی سی ٹی وی ٹیکنیشن', 13),
  ('cat-home-appliance-repair', 'Home Appliance Repair', 'گھریلو آلات کی مرمت', 14),
  ('cat-construction-services', 'Construction Services', 'تعمیراتی خدمات', 15),
  ('cat-water-filtration-services', 'Water Filtration Services', 'واٹر فلٹریشن خدمات', 16),
  ('cat-generator-repair', 'Generator Repair', 'جنریٹر ریپئر', 17),
  ('cat-industrial-machinery-repair', 'Industrial Machinery Repair', 'صنعتی مشینری کی مرمت', 18),
  ('cat-cleaning-services', 'Cleaning Services', 'صفائی کی خدمات', 19),
  ('cat-transport-services', 'Transport Services', 'ٹرانسپورٹ خدمات', 20),
  ('cat-tailoring-services', 'Tailoring Services', 'سلائی کی خدمات', 21),
  ('cat-general-maintenance', 'General Maintenance', 'جنرل مینٹیننس', 22),
  ('cat-other-services', 'Other Services', 'دیگر خدمات', 23);
INSERT INTO areas (id, city, name_en, name_ur, sort_order) VALUES
  ('area-kpt-city', 'Khairpur Tamewali', 'Khairpur Tamewali (city)', 'خیرپور ٹامیوالی (شہر)', 1),
  ('area-kpt-nearby', 'Khairpur Tamewali', 'Nearby villages', 'قریبی دیہات', 2);
