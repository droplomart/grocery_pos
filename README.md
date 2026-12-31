# Grocery POS

Tariq Hussan Grocery (Sajja, Sharjah) POS system. Server side lives at
`grocery.droplomart.com/pos` on the droplom1/bdix13 hosting, using the
`droplom1_grocery` database with separate `pos_*` tables only — the existing
delivery tables are not touched.

## Layout

- `backend/pos/` — PHP 8.2 API (PDO, prepared statements). Extracting
  `grocery-pos-backend.zip` in the grocery document root creates `/pos`.
- `backend/tests/` — totals calculation test (needs PHP CLI).
- `grocery-pos-backend.zip` — deploy package, no real `config.php` inside.

## Deploy (parent/operator steps)

1. Back up the `droplom1_grocery` database first.
2. Extract the zip in `/home/droplom1/grocery.droplomart.com/` so `pos/` appears.
3. Copy `pos/config.sample.php` to `pos/config.php` and fill in the database
   name/user/password. Never commit `config.php` (it is gitignored).
4. Run `pos/install.sql` in phpMyAdmin against `droplom1_grocery`
   (creates only `pos_*` tables; safe to re-run, seeds use INSERT IGNORE,
   `next_receipt_no` starts at 1000).
5. Set the login PIN hash in `pos_settings` (`pin_hash`): generate with
   `php -r "echo password_hash('YOUR_PIN', PASSWORD_DEFAULT), PHP_EOL;"`
   on the server and UPDATE the row. Until then login returns `pin_not_set`.
6. Optional: put a Gemini API key in `config.php` to enable
   `photo_details.php`; without a key it honestly returns `not_configured`.
7. Verify `https://grocery.droplomart.com/pos/api/health.php`.

## Receipt rules

Receipt No starts at 1000 and increments atomically on the server.
Selling prices include 5% VAT (total 1.00 = net 0.95 + VAT 0.05).
Clerk01, MachNo 0001, TRN on the receipt as per the shop's tax invoice.
