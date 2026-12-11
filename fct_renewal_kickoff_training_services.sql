{{ config(
    materialized = 'table',
    schema = 'finance',
    tags = ['gold', 'fact', 'renewals', 'kickoff']
) }}

-- CODE REVIEW CHANGE LOG (IDs and wording from Renewals_KickOff_Code_Review.html)
--   [MEDIUM F4 / LOW L5] qty was cast to decimal(35,2); quantities stay at (38,6) across the chain (done).
--   [LOW F31]    Cast to (35,2) of values carried at (38,6); state precision upstream.
--   [LOW F20]    Added Primary Keys / Business Fields / Measures banners (M6).
--   [LOW F15]    Account block already uses the shared macro (recommended: use it in all three facts).
--   [MEDIUM F3]  Inner join drops rows of accounts missing from dim_account; documented, add a reconciliation test.

select
    -- === Primary Keys ===
    -- [LOW F20] Section banners added to match the model standard (M6).
    cs.signal_type as record_type,
    -- === Business Fields ===
    -- Account attributes (shared macro, same block as the other two facts; see F15)
    {{ renewal_kickoff_account_columns('act') }},
    cs.book_date,
    cs.fpc,
    cs.product_cd,
    cs.product_family,
    cs.product_group,
    cs.product_name,
    cs.order_num,
    cs.finance_order_number,
    cs.purchase_order_num,
    -- === Measures ===
    -- [MEDIUM F4 / LOW L5 / F31] qty is decimal(38, 6) in vw_renewal_kickoff_signal; it is no longer narrowed to
    -- (35, 2). The book amount is money and stays at (35, 2). Update the YAML type of qty.
    cast(cs.qty as decimal(38, 6)) as qty,
    cast(cs.metric_value as decimal(35, 2)) as training_services_book_amount,

    -- === Metadata ===
    current_timestamp as edp_updated_at
-- [MEDIUM F3] Documented drop: the inner join removes training rows whose account is missing from dim_account.
-- Recommended: add a row-count reconciliation test against vw_renewal_kickoff_signal (TRAINING_SERVICES).
from {{ ref('vw_renewal_kickoff_signal') }} as cs
inner join {{ ref('int_renewal_kickoff_account') }} as act
    on cs.account_id = act.account_id
where
    cs.signal_scope = 'SFDC_ACCOUNT'
    and cs.signal_type = 'TRAINING_SERVICES'
