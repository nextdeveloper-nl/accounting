<?php

namespace NextDeveloper\Accounting\Database\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\SoftDeletes;

/**
 * Charges model.
 *
 * The priced side of usage: one row per resource, meter and closed hour, priced once
 * (see schemas/accounting_charges.sql). The table is partitioned monthly on hour_start.
 * Like UsageEvents it deliberately has no observer and no authorization scopes: rows are only
 * created through ChargesService. A customer-facing read API must go through a perspective model
 * that carries AuthorizationScope instead of reading this model directly.
 *
 * status: shadow (priced, not debited) | pending | charged | void
 * line_type: usage | contract_covered | contract_fee | reversal | adjustment
 *
 * @package NextDeveloper\Accounting\Database\Models
 */
class Charges extends Model
{
    use SoftDeletes;

    public $timestamps = true;

    protected $table = 'accounting_charges';

    protected $guarded = [];

    protected $casts = [
        'id'                    => 'integer',
        'iam_account_id'        => 'integer',
        'accounting_account_id' => 'integer',
        'object_id'             => 'integer',
        'pool_object_id'        => 'integer',
        'currency_id'           => 'integer',
        'price_catalog_id'      => 'integer',
        'contract_id'           => 'integer',
        'reverses_charge_id'    => 'integer',
        'credit_transaction_id' => 'integer',
        'usage_event_count'     => 'integer',
        'cap_applied'           => 'boolean',
        'hour_start'            => 'datetime',
        'charged_at'            => 'datetime',
        'metadata'              => 'array',
        'created_at'            => 'datetime',
        'updated_at'            => 'datetime',
        'deleted_at'            => 'datetime',
    ];
}
