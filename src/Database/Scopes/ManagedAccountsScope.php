<?php

namespace NextDeveloper\Accounting\Database\Scopes;

use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Scope;
use NextDeveloper\IAM\Helpers\UserHelper;

/**
 * Restricts accounting data to the customers of the acting account's sales team.
 *
 * Applies to every sales manager (role sales-manager, which plusclouds-sales-manager always carries as a companion
 * role), for any tenant. Platform-wide roles keep their normal visibility, even if the user also holds sales-manager.
 * Customers = crm_account_managers rows of the ACTING ACCOUNT (any manager of the account, not only the acting user),
 * pointing to a crm_account whose iam_account_id owns the accounting account. This is the same definition of "their
 * customers" that SalesManagerRole uses for crm_accounts, so the accounting tab and the CRM customer list agree.
 * Changed from per-user to per-account (and from plusclouds-sales-manager only to all sales managers): a sales
 * manager sees all invoices, usage events, transactions and contracts of the customers their account manages.
 */
class ManagedAccountsScope implements Scope
{
    //  Every sales manager. plusclouds-sales-manager is listed too, so a missing companion sales-manager row can never
    //  let that role bypass the restriction (fail closed).
    private const MANAGED_ONLY_ROLES = ['sales-manager', 'plusclouds-sales-manager'];

    private const PLATFORM_ROLES = ['system-admin', 'iam-admin', 'sales-admin', 'sales-manager-admin'];

    public function apply(Builder $builder, Model $model): void
    {
        // Not logged in / console: other scopes deal with it.
        if (! UserHelper::me()) {
            return;
        }

        $isManagedOnly = false;
        foreach (self::MANAGED_ONLY_ROLES as $role) {
            if (UserHelper::hasRole($role)) {
                $isManagedOnly = true;
                break;
            }
        }

        if (! $isManagedOnly) {
            return;
        }

        foreach (self::PLATFORM_ROLES as $role) {
            if (UserHelper::hasRole($role)) {
                return;
            }
        }

        $accountId = (int) UserHelper::currentAccount()->id;

        $builder->whereRaw('accounting_account_id in (
            select aa.id from accounting_accounts aa
            where aa.iam_account_id in (
                select ca.iam_account_id from crm_account_managers cam
                join crm_accounts ca on ca.id = cam.crm_account_id
                where cam.iam_account_id = ' . $accountId . '
                  and cam.deleted_at is null
            )
        )');
    }
}
