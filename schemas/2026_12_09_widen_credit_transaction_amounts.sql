-- PostgreSQL
-- Widen accounting_credit_transactions.amount / balance_after from numeric(10,6) to numeric(18,6).
--
-- Why (plusclouds/leo4#1487): staff recharges and gifts are entered in USD and are now converted to the
-- account's own currency before they are written. numeric(10,6) tops out at 9999.999999, so on a TRY
-- account (1 USD ≈ 51 TRY on 2026-12-09) any ledger row whose amount or balance_after reaches 10 000 TRY
-- fails with "numeric field overflow" and the whole recharge rolls back. Production checked read-only
-- on 2026-12-09: largest |amount| = 100, largest |balance_after| = 101, so the change loses nothing.
-- accounting_accounts.credit / balance are already numeric(18,6) (2026_09_24_widen_credit_precision.sql).
--
-- No views depend on accounting_credit_transactions (checked via pg_depend on 2026-12-09), so a plain
-- ALTER is enough. Idempotent: re-running is a no-op type change.

BEGIN;

ALTER TABLE accounting_credit_transactions
    ALTER COLUMN amount        TYPE numeric(18, 6),
    ALTER COLUMN balance_after TYPE numeric(18, 6);

COMMIT;
