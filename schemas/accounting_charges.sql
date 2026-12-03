-- PostgreSQL
--
-- accounting_charges
--
-- The priced side of usage. accounting_usage_events stays a pure, unpriced statement of what
-- happened (rows are never edited); this table holds what that usage cost. One row = one charge
-- line: one resource, one meter, one closed hour, priced once. Lines are never edited either:
-- a repricing or a retroactive contract coverage is a new row (line_type 'reversal' pointing at
-- the line it cancels, then the corrected line).
--
-- Why not accounting_credit_transactions: that table is the MONEY ledger, one row per balance
-- change. It cannot hold a shadow (computed, not debited) charge, has no quantity / unit price /
-- price source snapshot, no idempotency key, and one ledger row per resource-hour would flood it.
-- The ledger debit is one row per account per rating batch; each charge line points at it through
-- credit_transaction_id, so every debit traces back to the exact hours and prices behind it.
--
-- status:
--   shadow   priced, nothing debited (December 2026 comparison run, and any account not yet live)
--   pending  priced, to be debited by the next batch
--   charged  debited, credit_transaction_id is set
--   void     cancelled (reversed or priced wrongly), kept as evidence
--
-- line_type:
--   usage             priced usage of the hour
--   contract_covered  hour covered by a contract: amount is 0 (or a discounted price), contract_id is set
--   contract_fee      the fixed fee of a contract, debited through the ledger on its billing date
--   reversal          cancels another line (reverses_charge_id), amount is the negative of it
--   adjustment        manual correction, with a reason in metadata
--
-- Price source snapshot: unit_price, currency_id, price_catalog_id (marketplace_product_catalogs.id,
-- the exact versioned price book row used) are copied onto every line, so a later price change never
-- rewrites history. amount is in the price currency; amount_usd is what is debited, converted at
-- exchange_rate at rating time (CreditHelper debits in USD and converts to the account currency).
--
-- Partitioned monthly on hour_start, same as accounting_usage_events. A partition for each month
-- must exist BEFORE its first hour (inserts for a month without one fail).
-- This file is applied manually (no Laravel migration).

CREATE TABLE accounting_charges (
    id BIGSERIAL,
    uuid UUID NOT NULL DEFAULT gen_random_uuid(),
    iam_account_id BIGINT NOT NULL REFERENCES iam_accounts(id),
    accounting_account_id BIGINT NOT NULL,

    -- What was charged: the meter and the resource (same keys as accounting_usage_events)
    meter TEXT NOT NULL,
    object_type TEXT,
    object_id BIGINT,
    resource_label TEXT,
    -- Pool that set the price (compute / storage / network / repository), when there is one
    pool_object_type TEXT,
    pool_object_id BIGINT,

    -- The closed hour this line covers (stored like the usage events: local wall-clock time)
    hour_start TIMESTAMPTZ NOT NULL,

    -- Sum of the usage events of the hour, in the meter's unit
    quantity NUMERIC(20,6) NOT NULL,
    unit TEXT NOT NULL,
    usage_event_count INTEGER NOT NULL DEFAULT 0,

    -- Price snapshot
    unit_price NUMERIC(20,8) NOT NULL,
    currency_id BIGINT,
    price_catalog_id BIGINT,
    amount NUMERIC(20,8) NOT NULL,
    amount_usd NUMERIC(20,8) NOT NULL,
    exchange_rate NUMERIC(20,8),
    -- true when the monthly cap per resource reduced this hour's amount
    cap_applied BOOLEAN NOT NULL DEFAULT FALSE,

    line_type TEXT NOT NULL DEFAULT 'usage',
    -- accounting_contracts.id, for contract_covered and contract_fee lines
    contract_id BIGINT,
    reverses_charge_id BIGINT,

    status TEXT NOT NULL DEFAULT 'shadow',
    -- accounting_credit_transactions.id of the debit that paid this line (status charged)
    credit_transaction_id BIGINT,
    charged_at TIMESTAMPTZ,

    -- account:meter:object:hour:line_type key; makes retries safe, a rerun never prices an hour twice
    idempotency_key TEXT NOT NULL,
    metadata JSON,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    deleted_at TIMESTAMPTZ,

    -- Primary and unique keys must include the partition key
    PRIMARY KEY (id, hour_start),
    UNIQUE (idempotency_key, hour_start)
) PARTITION BY RANGE (hour_start);

-- Statements, runway and the December comparison: everything for an account in a window
CREATE INDEX accounting_charges_account_hour_idx
    ON accounting_charges (iam_account_id, hour_start);

-- Monthly cap per resource: month-to-date charged of one resource and meter
CREATE INDEX accounting_charges_object_meter_hour_idx
    ON accounting_charges (object_type, object_id, meter, hour_start);

-- The debit batch picks up priced lines that are not debited yet
CREATE INDEX accounting_charges_pending_idx
    ON accounting_charges (hour_start)
    WHERE status = 'pending';

-- Trace from a ledger row back to its lines
CREATE INDEX accounting_charges_credit_transaction_idx
    ON accounting_charges (credit_transaction_id)
    WHERE credit_transaction_id IS NOT NULL;

-- Monthly partitions, same bounds convention as accounting_usage_events (+00 labels, local wall time).
-- December 2026 is the shadow month, 2027 so the first year needs no manual partition work.
CREATE TABLE accounting_charges_2026_12 PARTITION OF accounting_charges
    FOR VALUES FROM ('2026-12-01 00:00:00+00') TO ('2027-01-01 00:00:00+00');
CREATE TABLE accounting_charges_2027_01 PARTITION OF accounting_charges
    FOR VALUES FROM ('2027-01-01 00:00:00+00') TO ('2027-02-01 00:00:00+00');
CREATE TABLE accounting_charges_2027_02 PARTITION OF accounting_charges
    FOR VALUES FROM ('2027-02-01 00:00:00+00') TO ('2027-03-01 00:00:00+00');
CREATE TABLE accounting_charges_2027_03 PARTITION OF accounting_charges
    FOR VALUES FROM ('2027-03-01 00:00:00+00') TO ('2027-04-01 00:00:00+00');
CREATE TABLE accounting_charges_2027_04 PARTITION OF accounting_charges
    FOR VALUES FROM ('2027-04-01 00:00:00+00') TO ('2027-05-01 00:00:00+00');
CREATE TABLE accounting_charges_2027_05 PARTITION OF accounting_charges
    FOR VALUES FROM ('2027-05-01 00:00:00+00') TO ('2027-06-01 00:00:00+00');
CREATE TABLE accounting_charges_2027_06 PARTITION OF accounting_charges
    FOR VALUES FROM ('2027-06-01 00:00:00+00') TO ('2027-07-01 00:00:00+00');
CREATE TABLE accounting_charges_2027_07 PARTITION OF accounting_charges
    FOR VALUES FROM ('2027-07-01 00:00:00+00') TO ('2027-08-01 00:00:00+00');
CREATE TABLE accounting_charges_2027_08 PARTITION OF accounting_charges
    FOR VALUES FROM ('2027-08-01 00:00:00+00') TO ('2027-09-01 00:00:00+00');
CREATE TABLE accounting_charges_2027_09 PARTITION OF accounting_charges
    FOR VALUES FROM ('2027-09-01 00:00:00+00') TO ('2027-10-01 00:00:00+00');
CREATE TABLE accounting_charges_2027_10 PARTITION OF accounting_charges
    FOR VALUES FROM ('2027-10-01 00:00:00+00') TO ('2027-11-01 00:00:00+00');
CREATE TABLE accounting_charges_2027_11 PARTITION OF accounting_charges
    FOR VALUES FROM ('2027-11-01 00:00:00+00') TO ('2027-12-01 00:00:00+00');
CREATE TABLE accounting_charges_2027_12 PARTITION OF accounting_charges
    FOR VALUES FROM ('2027-12-01 00:00:00+00') TO ('2028-01-01 00:00:00+00');
