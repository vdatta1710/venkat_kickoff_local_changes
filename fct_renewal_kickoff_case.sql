{{ config(
    materialized = 'table',
    schema = 'finance',
    tags = ['gold', 'fact', 'renewals', 'kickoff']
) }}

-- CODE REVIEW CHANGE LOG (IDs and wording from Renewals_KickOff_Code_Review.html)
--   [LOW F20]    Added Primary Keys / Business Fields / Measures banners (M6).
--   [LOW F15]    Account block already uses the shared macro (recommended: use it in all three facts).
--   [LOW F31]    Cast to (35,2) of values carried at (38,6); state precision upstream.
--   [MEDIUM F3]  Inner join drops cases of accounts missing from dim_account; documented, add a reconciliation test.

select
    -- === Primary Keys ===
    -- [LOW F20] Section banners added to match the model standard (M6).
    cs.signal_type as record_type,
    -- === Business Fields ===
    -- Account attributes (shared macro, same block as the other two facts; see F15)
    {{ renewal_kickoff_account_columns('act') }},
    cs.ib_account_id,
    cs.case_contact_name,
    cs.case_id,
    cs.case_number,
    cs.case_origin,
    cs.case_owner_name,
    cs.case_status,
    cs.case_subject,
    cs.severity,
    cs.case_created_date,
    cs.case_created_timestamp,
    cs.entitlement_name,
    -- === Measures ===
    -- [LOW F31] cost_per_case is money, so decimal(35, 2) is right here. Recommended: state the precision
    -- upstream in vw_renewal_kickoff_signal so this cast is not narrowing a (38, 6) value.
    cast(cs.cost_per_case as decimal(35, 2)) as cost_per_case,

    -- === Metadata ===
    current_timestamp as edp_updated_at
-- [MEDIUM F3] Documented drop: the inner join removes cases whose account is missing from dim_account.
-- Recommended: add a row-count reconciliation test against vw_renewal_kickoff_signal (CASE, SFDC_ACCOUNT).
from {{ ref('vw_renewal_kickoff_signal') }} as cs
inner join {{ ref('int_renewal_kickoff_account') }} as act
    on cs.account_id = act.account_id
where
    cs.signal_scope = 'SFDC_ACCOUNT'
    and cs.signal_type = 'CASE'
