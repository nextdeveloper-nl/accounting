<?php

namespace NextDeveloper\Accounting\Services;

use Carbon\Carbon;
use NextDeveloper\Accounting\Database\Models\Charges;

/**
 * Writes rows to the append-only accounting_charges table.
 *
 * Charge lines are never edited in their priced fields: a repricing or a retroactive contract coverage is a
 * new line (reversal + corrected line). Every write is idempotent on (idempotency_key, hour_start), so a rating
 * job can be retried or re-run for the same hour without pricing it twice. Only the settlement fields move
 * after the insert (status, credit_transaction_id, charged_at), through markCharged() and void().
 *
 * @package NextDeveloper\Accounting\Services
 */
class ChargesService
{
    private const COLUMNS = [
        'iam_account_id', 'accounting_account_id', 'meter', 'object_type', 'object_id', 'resource_label',
        'pool_object_type', 'pool_object_id', 'hour_start', 'quantity', 'unit', 'usage_event_count',
        'unit_price', 'currency_id', 'price_catalog_id', 'amount', 'amount_usd', 'exchange_rate', 'cap_applied',
        'line_type', 'contract_id', 'reverses_charge_id', 'status', 'credit_transaction_id', 'charged_at',
        'idempotency_key', 'metadata',
    ];

    /**
     * Bulk insert, one INSERT ... ON CONFLICT DO NOTHING per chunk. Rows that already exist are skipped
     * and never overwritten.
     *
     * @param array<int, array> $rows Column values, see COLUMNS; iam_account_id, accounting_account_id, meter,
     *                                hour_start, quantity, unit, unit_price, amount, amount_usd and
     *                                idempotency_key are required.
     *
     * @return int Number of rows actually inserted.
     */
    public static function recordMany(array $rows): int
    {
        if (!$rows) {
            return 0;
        }

        $inserted = 0;

        foreach (array_chunk($rows, 500) as $chunk) {
            $prepared = array_map(function ($row) {
                // Same convention as usage events: stored as local wall-clock time of the app timezone.
                $row['hour_start'] = Carbon::parse($row['hour_start'])->setTimezone(config('app.timezone'));

                $values = [];

                foreach (self::COLUMNS as $column) {
                    $values[$column] = $row[$column] ?? null;
                }

                $values['line_type'] = $values['line_type'] ?? 'usage';
                $values['status'] = $values['status'] ?? 'shadow';
                $values['cap_applied'] = (bool) ($values['cap_applied'] ?? false);
                $values['usage_event_count'] = $values['usage_event_count'] ?? 0;
                $values['metadata'] = $values['metadata'] === null ? null : json_encode($values['metadata']);

                return $values;
            }, $chunk);

            $inserted += Charges::insertOrIgnore($prepared);
        }

        return $inserted;
    }

    /**
     * Settles priced lines against the ledger debit that paid them. Only lines that are still pending move.
     *
     * @param array<int, int> $chargeIds
     *
     * @return int Number of lines settled.
     */
    public static function markCharged(array $chargeIds, int $creditTransactionId): int
    {
        if (!$chargeIds) {
            return 0;
        }

        return Charges::whereIn('id', $chargeIds)
            ->where('status', 'pending')
            ->update([
                'status'                => 'charged',
                'credit_transaction_id' => $creditTransactionId,
                'charged_at'            => Carbon::now(),
            ]);
    }
}
