# Zahi Karigar user manual

Zahi Karigar (زاہی کاریگر) by Zahi Tech is business software for home and business service providers: AC,
fridge, washing machine, electrician, plumber, carpenter, painter, solar, CCTV, computer and mobile repair, and more.
**Zahi Karigar Mobile** runs on Android phones and tablets. **Zahi Karigar Pro** runs on Windows PCs.
Both work fully without internet. All data stays on your own device.

An Urdu version of this guide is in `USER_MANUAL_UR.md`. The app itself can be switched between English and اردو at any time
(Settings → Language).

---

## 1. First start

The setup wizard has five steps:

1. **Language**: English or اردو, and light or dark mode.
2. **Business**: choose *I work alone (individual karigar)*, which hides staff, users and payroll, or
   *I run a shop / business with staff*. Then business name, owner name, mobile and WhatsApp number, address, city,
   main service category and working hours. You can add a logo; it appears on invoices and quotations.
3. **Owner login**: your username, a password of at least 8 characters, and an optional 4 to 6 digit PIN for quick unlock.
4. **Invoices**: message at the bottom of invoices, terms, default tax percent (0 if you do not charge tax), payment due
   days, default service warranty days, and printer paper (A4, 80 mm or 58 mm slip).
5. **Backup key**: the app shows a **recovery key** (like `ABCDE-FGHIJ-KLMNO-PQRST`). **Write it on paper and keep it safe.**
   Every backup is locked with it. Without it a backup cannot be opened on another device.

The app starts a 30-day trial. See section 15 for licences.

## 2. Moving around

- **Windows**: the menu is on the left. Shortcuts: `Ctrl+N` new job, `Ctrl+K` customers, `Ctrl+I` invoices,
  `Ctrl+B` backup, `Ctrl+L` lock, `Ctrl+1` to `Ctrl+9` open menu items in order.
- **Android**: tap the menu button at the top left.
- Every list has a search box at the top. Search customers by name or phone, jobs by number, items by name, SKU or barcode.
- The app locks itself after a few idle minutes (default 5, change in Settings). Unlock with your password or PIN.

## 3. Home (dashboard)

**Work**: pending jobs, completed today, overdue jobs, upcoming bookings (7 days), low stock items, warranties ending in
15 days, service due this week. **Money** (for users allowed to see it): received today, expenses today, customers owe
you, cash + bank + wallets, profit this month. Quick buttons: New job, New customer, Payment received, Expense, Quotation.
Tap a tile to open the full list.

## 4. Customers

- **New customer**: name, mobile number (used to find duplicates), WhatsApp, customer type (home, shop, office, company),
  address. Add more addresses and **equipment** (for example "Split AC, Gree, installed 2025-05-10, next service date").
- A customer page shows details, addresses, equipment, jobs, and the **account**: invoices, payments, how much the
  customer owes and any advance held. **Statement** prints, shares or exports the customer's account.
- **Archive** hides a customer without deleting history. **Delete** is only possible when the customer has no records.
- **Export CSV** saves the list for Excel.

## 5. Jobs (job cards)

- **New job** (`Ctrl+N`): choose the customer (or create one), job type (*in-shop repair*, *on-site visit*, or
  *installation / project*), service category, equipment, problem, priority, estimated cost and expected completion date.
  You can record an **advance payment** at the same time.
- Job statuses: New, Scheduled, Assigned, Inspection, Quotation pending, Approval pending, In progress, Waiting for parts,
  Completed, Delivered, Cancelled. **Change status** records who changed it and when (the history is on the job).
- **Assign technician** (business mode).
- **Add part**: *From my stock* takes it out of stock automatically; *Bought from outside* records the cost only.
  Cancelling a job puts stock parts back.
- **Photos**: *Before repair* and *After repair*, from the camera or gallery.
- **Job card (print / PDF)** for the customer or the technician.
- **Invoice** creates the bill from the job's parts and labour.

## 6. Bookings (calendar)

- Day, week and month views. Filter by technician.
- **New booking**: title, customer, location, time, duration, technician, reminder.
- If the technician already has a booking at that time the app warns you ("Book anyway?").
- **Reschedule / edit**, **Mark done**, **Cancel booking**, **Customer not available**.
- Reminders appear as phone or PC notifications when the reminder time comes (the app must have notification permission).
- **WhatsApp: booking confirmation** opens WhatsApp with the message ready; you press send.

## 7. Quotations

- **New quotation**: customer, work details, items, discount, tax, valid for (days), terms.
- Status: Draft, Sent (**Mark as sent**), Approved, Rejected (**Customer decision**), Expired (after the valid date).
- Approved quotations can become a job (**Make job card**) or an invoice (**Make invoice**). **Duplicate** copies one.
- **Print / PDF / WhatsApp** to send it.

## 8. Invoices and payments

- Invoices are numbered automatically. **New invoice (counter sale)** is for sales without a job.
- Discount, tax, advance already paid and the balance are worked out for you.
- **Receive payment**: Cash, Bank Transfer, JazzCash, Easypaisa, Credit or Other, into the account you choose.
  Part payments are allowed. The app will not take more than the balance and blocks the same payment being saved twice.
- **No invoice (advance / on account)**: money received before an invoice exists; it is used on the next invoice.
- **Credit note / return**: refunds or returned items. Stock items go back into stock.
- **Void** cancels a wrong invoice or payment with a reason; nothing is silently deleted (the audit log keeps it).
- **Print / PDF / WhatsApp**: A4 paper or 58/80 mm thermal receipts (Settings → Invoices/quotations/printing).
  **Receipt: print / PDF / WhatsApp** for a single payment.

## 9. Khata / Accounts

- **Cashbook**: every rupee in and out of each cash, bank and wallet account (JazzCash, Easypaisa) with running balance.
- **New entry**: expenses (rent, fuel, tools…), other income, owner investment or owner withdrawal.
- **Move money between accounts** (for example shop drawer to bank).
- **Close this day**: count the money and type it; the app shows any difference. A closed day cannot be changed
  (except by someone with the back-dating permission).
- Unpaid invoices are not counted as cash. Owner investment is not counted as profit.
- **Expense categories** can be added in English and Urdu.

## 10. Stock

- **New item**: name, SKU/code, barcode, unit, purchase and sale price, minimum stock, supplier, warranty days.
- Stock goes down when a part is used on a job or sold on an invoice, and back up when cancelled or returned.
- Stock cannot go below zero unless the user has that special permission.
- **Add stock (correction)**, **Remove stock (correction)**, **Mark damaged**, each with a reason.
- **Stock movement history** for every item. **Stock value (at cost)** uses the average purchase cost.

## 11. Suppliers and purchases

Suppliers with contact details and opening balance; purchases add stock and record what you owe; supplier payments
reduce it. The supplier page shows the account.

## 12. Staff (business mode)

Staff details, monthly salary and commission (percent or amount per job), **Attendance** (**Mark today**),
**Give advance**, **Pay salary** (can deduct advances), and **Performance** (jobs assigned and completed, repeat repairs).
Staff can be linked to a login user.

## 13. Warranty and service history

- Warranties are created from completed jobs or added by hand, with the start date, days and what is covered.
- **Warranty claim (opens a repeat job)** records the problem and opens a new job linked to the original.
- **Service due** lists equipment whose next service date is near; **WhatsApp reminder** prepares a message.
- **Warranty certificate (print / PDF)**.

## 14. WhatsApp messages

The app prepares messages and opens WhatsApp; **you** press send. It never sends anything by itself and never sends
bulk messages. Templates (English and Urdu) for: job received, job completed, ready for delivery, invoice, payment
received, quotation, booking confirmation, payment reminder, warranty expiry, service due. Edit them in
**WhatsApp messages → Templates**; words in braces such as `{customer}` and `{amount}` are filled in automatically.
The **Sent history** tab shows what was prepared.

## 15. Reports

19 reports: daily, monthly and annual sales, income and expense, profit and loss, cash flow, customer outstanding,
supplier outstanding, technician performance, job completion, pending jobs, category revenue, service profitability,
inventory, low stock, purchases, warranty claims, salary and commission, and the activity (audit) log.
Choose dates, then **PDF**, **CSV** (Excel), **print** or **share**. Money reports need the financial-reports permission.

## 16. Backup and restore

- **Backup now** saves an encrypted `.zkbak` file. On Windows the default folder is `E:\ZahiKarigar Backups` if an E: drive
  exists. **USB drive or folder** saves to a USB stick.
- **Automatic backup** (on by default on Windows, off by default on Android): once a day when the app is open, keeping
  the newest copies (you choose how many).
- **Back up and share file** sends the backup to Google Drive, WhatsApp, email or any app.
- **Google Drive** (Android): direct backup to your own Google Drive, once Zahi Tech has set it up in your build.
- **Restore from file**: choose a `.zkbak` file. The app shows what is inside (business, date, number of records) and
  checks it is not damaged. You must type `RESTORE` to confirm. **Before restoring, the app saves a safety backup of your
  current data.** Then you log in again.
- A backup from another phone or PC needs that business's recovery key (**Show recovery key** in Backup & Restore, owner only).

## 17. Users and roles

Roles: **Owner, Manager, Accountant, Receptionist, Technician**. Each has a list of what it may do; the owner can change
them (**Roles**) and give or remove single permissions for one user. Technicians see only their own jobs unless allowed more.
The rules are checked inside the app's logic, not only by hiding buttons. The **Activity log** records logins, changes,
cancellations, restores and licence events.

## 18. Licence

**Settings → Licence** shows the state, days left and your **device code**. To activate or renew: send the device code to
Zahi Tech, receive a `.zkl` file, then **Activate or renew** and choose the file.
When a licence or trial ends, **nothing is deleted**: the app becomes read-only (view, search, print, export, back up)
until you activate again. Keep your device date and time correct; if the clock is moved back, the app pauses changes.

## 19. Help and safety tips

- Write down the recovery key and keep backups on a second device (USB or your own Google Drive).
- Give each worker their own login; do not share the owner password.
- Update the app with the installer or APK from Zahi Tech only. Updates keep your data.
