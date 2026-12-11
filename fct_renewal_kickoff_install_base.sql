{{ config(
    materialized = 'table',
    schema = 'finance',
    tags = ['gold', 'fact', 'renewals', 'kickoff']
) }}

-- Install-base grain of the renewal kickoff fact: one row per install-base record, asset action source and
-- order line, enriched with the account, order, asset, product and account-level signal summary.
-- The record-type facts (this model, fct_renewal_kickoff_case, fct_renewal_kickoff_training_services) are
-- stacked by fct_renewal_kickoff.
-- Code review (Medium and Low items) changes are tagged [MEDIUM Fx] / [LOW Fx] in the comments below.
--
-- CODE REVIEW CHANGE LOG (IDs and wording from Renewals_KickOff_Code_Review.html)
-- Fixed in this file:
--   [MEDIUM F4]  Ratios and intensities cast to decimal(35,2); quantities narrowed from (38,6) to (35,2).
--                Fix: ratios decimal(18,6)+, quantities (38,6); update both YAMLs.
--   [LOW L5]     intensity, months_avg*, metric_value_* ratios stored at money scale (35,2).
--                Fix: cast ratios to decimal(18,6) or wider; keep quantities at (38,6) across the chain.
--   [LOW F16]    Window partition by nullable install_base_id pools order-only rows.
--                Fix: partition by coalesce(install_base_id, order_line_id).
-- Documented only (fix is outside this file):
--   [MEDIUM F2 / G7] Two as-of variables (as_of_date() vs renewal_kickoff_as_of_date()); make one delegate to the other and validate the format.
--   [MEDIUM F3]  Inner join to int_renewal_kickoff_account drops accounts missing from dim_account; document the drop and add a reconciliation test.
--   [MEDIUM L3]  First-row flag only on INSTALL_BASE rows; fixed across record types in fct_renewal_kickoff.
--   [LOW F21]    last_refreshed duplicates edp_updated_at; keep one.
--   [LOW F23]    First-row flag can land on an order-only row; document, consider an account-grain model.

-- Account attributes, used for the account itself and for the distributor and reseller names.
with kickoff_account as (
    select
        account_geo,
        account_id,
        account_name,
        account_region,
        cdr_email,
        cdr_user_name,
        cust_since_dt,
        customer_until_date,
        email,
        email_id,
        industry,
        preferred_partner_id,
        rcn_employee_count,
        reporting_customer_name,
        sa_email,
        sa_user_name,
        sales_designation,
        sales_play,
        sales_rep,
        territory_id,
        uber_ultimate_industry,
        uber_ultimate_name,
        usr_name,
        uu_employee_total
    from {{ ref('int_renewal_kickoff_account') }}
),

-- Product dates and names; read for the install-base product and for the bundle product.
src_product as (
    select
        product_id,
        product_code,
        product_name,
        finance_product_category,
        end_of_sale,
        end_of_support
    from {{ ref('dim_product') }}
),

-- Asset status and lifecycle dates (deleted assets are excluded).
src_asset as (
    select
        asset_id,
        asset_status,
        activation_id as asset_activation_id,
        lifecycle_start_date as asset_lifecycle_start_date,
        lifecycle_end_date as asset_lifecycle_end_date
    from {{ ref('dim_asset') }}
    where coalesce(is_deleted, false) = false
)

select
    'INSTALL_BASE' as record_type,
    -- === Primary Keys ===
    act.account_id,
    trn.install_base_id,
    trn.asset_id,
    trn.ib_product_id,
    trn.order_line_id,
    trn.assetactionsource_id,
    act.territory_id,
    act.preferred_partner_id,
    trn.ib_bundle_id as bundle_id,
    -- === Business Fields ===
    -- Account attributes
    act.reporting_customer_name,
    act.account_name,
    act.sales_rep,
    act.email,
    act.sales_designation,
    act.industry,
    act.cust_since_dt,
    act.customer_until_date,
    act.uber_ultimate_name,
    act.uber_ultimate_industry,
    act.account_geo,
    act.account_region,
    act.sales_play,
    -- Install-base attributes
    trn.ib_type as install_base_type,
    trn.ib_name as install_base_name,
    trn.asset_product_cd as sku,
    trn.ib_product_family,
    trn.ib_product_name,
    trn.ib_product_generation,
    trn.ib_install_date as install_date,
    trn.ib_maintenance_start_date as maintenance_start_date,
    trn.ib_maintenance_end_date as maintenance_end_date,
    trn.ib_serial_number as serial_number,
    trn.ib_serial_number_new as serial_number_new,
    trn.ib_status as status,
    -- Product lifecycle dates
    ib_prd.end_of_sale as install_base_end_of_sale_date,
    ib_prd.end_of_support as install_base_end_of_support_date,
    -- Added: IFNULL replacements for Tableau (SKU_Status): install-base date, otherwise the bundle date.
    coalesce(ib_prd.end_of_sale, bndl_prd.end_of_sale) as end_of_sale_date_effective,
    coalesce(ib_prd.end_of_support, bndl_prd.end_of_support) as end_of_support_date_effective,
    trn.ib_virtual_machine_flag as virtual_machine_flag,
    -- Distributor and reseller of the order
    dst.account_name as distributor_name,
    rsl.account_name as reseller_name,
    -- True when the row belongs to the latest asset action source of its asset
    coalesce(aas.latest_asset_action_source = 1, false) as latest_asset_action_source_flag,
    -- [LOW F21] last_refreshed duplicates edp_updated_at. Recommended: keep one. Kept for now because the
    -- Tableau workbook may read it; drop it once BI confirms it is unused.
    current_timestamp() as last_refreshed,
    -- [MEDIUM F2 / G7] Recommended: as_of_date() and renewal_kickoff_as_of_date() (macros/renewal_kickoff_signal.sql)
    -- must be one variable: make one macro delegate to the other and validate the date format. This also
    -- applies to the as_of_date() call in the final WHERE. A back-dated rebuild otherwise mixes dates.
    -- The macros are outside this file, so the fix is still to do there.
    {{ as_of_date() }} as as_of_date,
    -- Order attributes
    ord.order_number,
    ord.order_type,
    ord.fin_order_number,
    ord.po_number,
    ord.start_date as order_start_date,
    ord.end_date as order_end_date,
    ord.product_code,
    -- Bundle host product
    trn.ib_bundle_name as bundle_name,
    bndl_prd.product_code as bundle_product_code,
    bndl_prd.product_name as bundle_product_name,
    bndl_prd.finance_product_category as bundle_finance_product_category,
    -- Asset attributes
    ast.asset_status,
    ast.asset_activation_id,
    -- Added: IFNULL replacement for Tableau Activations ID/Serial Number (Tableau adds the '#' prefix).
    coalesce(ast.asset_activation_id, trn.ib_serial_number) as activation_id_or_serial_number,
    ast.asset_lifecycle_start_date,
    ast.asset_lifecycle_end_date,
    trn.ib_start_date,
    trn.ib_end_date,
    -- Latest signal dates of the account
    sig.latest_case_date,
    sig.latest_training_services_date,
    sig.latest_closed_won_opportunity_date,
    sig.latest_token_usage_date,
    -- === Measures ===
    act.uu_employee_total,
    act.rcn_employee_count,
    -- [MEDIUM F4 / LOW L5] Quantities are kept at decimal(38, 6) (was decimal(35, 2)) so they are not narrowed.
    -- Update the YAML column types of this model and fct_renewal_kickoff to match.
    cast(trn.ib_qty as decimal(38, 6)) as install_base_qty,
    -- Tableau: { FIXED [install_base_id] : MAX([install_base_qty]) }
    -- [LOW F16] Partition by coalesce(install_base_id, order_line_id) so order-only rows (null install_base_id)
    -- are not pooled into one window.
    cast(
        max(trn.ib_qty) over (partition by coalesce(trn.install_base_id, trn.order_line_id)) as decimal(38, 6)
    ) as install_base_qty_1,
    cast(trn.ib_unassigned_qty as decimal(38, 6)) as install_base_unassigned_qty,
    -- Tableau: { FIXED [install_base_id] : MAX([install_base_unassigned_qty]) }
    cast(
        max(trn.ib_unassigned_qty) over (partition by coalesce(trn.install_base_id, trn.order_line_id))
        as decimal(38, 6)
    ) as install_base_unassigned_qty_1,
    cast(ord.order_quantity as decimal(38, 6)) as order_quantity,
    -- Tableau local name: Licensed Quantity
    cast(ord.order_quantity as decimal(38, 6)) as licensed_quantity,
    cast(trn.ib_bundle_install_base_qty as decimal(38, 6)) as ib_bundle_install_base_qty,
    -- Account-level signal counts (repeated on every row of the account, not additive)
    sig.case_count,
    sig.open_case_count,
    sig.training_services_order_line_count,
    sig.closed_won_opportunity_count,
    -- [MEDIUM F4 / LOW L5] Ratios, averages and intensities are cast to decimal(18, 6) (was decimal(35, 2),
    -- the money scale, which rounds them). Token totals stay at decimal(35, 2). Update both YAMLs.
    -- Token usage windows
    cast(sig.token_reporting_12m as decimal(35, 2)) as token_reporting_12m,
    cast(sig.token_management_12m as decimal(35, 2)) as token_management_12m,
    cast(sig.token_reporting_daily_max_12m as decimal(35, 2)) as token_reporting_daily_max_12m,
    cast(sig.token_reporting_months_avg_3m as decimal(18, 6)) as token_reporting_months_avg_3m,
    cast(sig.token_management_daily_max_12m as decimal(35, 2)) as token_management_daily_max_12m,
    cast(sig.token_management_months_avg_3m as decimal(18, 6)) as token_management_months_avg_3m,
    cast(sig.token_protocol_server_current as decimal(35, 2)) as token_protocol_server_current,
    -- HG Insights cloud intensity
    cast(sig.hg_aws_intensity as decimal(18, 6)) as hg_aws_intensity,
    cast(sig.hg_azure_intensity as decimal(18, 6)) as hg_azure_intensity,
    cast(sig.hg_gcp_intensity as decimal(18, 6)) as hg_gcp_intensity,
    -- Summary columns safe at SFDC-account grain
    sig.reporting_token_category as category,
    cast(sig.daily_tokens_max_management as decimal(35, 2)) as daily_tokens_max_management,
    cast(sig.management_tokens as decimal(35, 2)) as management_tokens,
    cast(sig.months_avg_management as decimal(18, 6)) as months_avg,
    cast(sig.months_avg_reporting as decimal(18, 6)) as months_avg_query18,
    sig.management_token_object_type as object_type,
    sig.opportunity_close_date,
    sig.opportunity_id,
    sig.opportunity_name,
    cast(sig.tokens_rpt as decimal(35, 2)) as tokens_rpt,
    cast(sig.hg_max_intensity as decimal(18, 6)) as intensity,
    -- Typed NULL: access is governed by attribute-based access control, no territory login is carried
    cast(null as string) as login_id,
    act.usr_name,
    act.email_id,
    sig.hg_insights_vendor,
    sig.hg_insights_product,
    -- Signal summary: month stamps and opportunity partners
    sig.timestamp_month_management,
    sig.timestamp_month_reporting,
    sig.reseller_name_opp,
    sig.distributor_name_opp,
    sig.sfdc_account_id,
    -- Feature adoption and token detail
    sig.adopted_flg,
    sig.feature,
    act.cdr_user_name,
    act.cdr_email,
    act.sa_user_name,
    act.sa_email,
    cast(sig.daily_tokens_max_reporting as decimal(35, 2)) as daily_tokens_max_reporting,
    sig.opportunity_stage,
    sig.is_extrapolated,
    sig.dns_primary_authoritative,
    sig.dns_secondary_authoritative,
    sig.grid_id,
    sig.member_id,
    sig.collected_at,
    sig.curated_at,
    -- Query9 protocol-server fields
    sig.timestamp_day,
    sig.uddi_server_type,
    sig.protocol_server_type as type,
    cast(sig.monthly_tokens_max as decimal(35, 2)) as monthly_tokens_max,
    cast(sig.daily_tokens_max_servers as decimal(35, 2)) as daily_tokens_max_query9,
    cast(sig.months_avg_servers as decimal(18, 6)) as months_avg_servers,
    -- Engineering-account metrics / grid / member (populated only where the identity bridge resolves)
    sig.warehoused_at,
    sig.collected_date_td,
    sig.collected_date_ddi,
    sig.collected_date_grid,
    cast(sig.annual_benefit as decimal(35, 2)) as annual_benefit,
    -- annual_cost_reduction is a ratio, so it uses decimal(18, 6) (see F4 / G10)
    cast(sig.annual_cost_reduction as decimal(18, 6)) as annual_cost_reduction,
    cast(sig.with_infoblox as decimal(35, 2)) as with_infoblox,
    cast(sig.without_infoblox as decimal(35, 2)) as without_infoblox,
    sig.metric_name_ddi,
    sig.metric_type_ddi,
    cast(sig.metric_value_ddi as decimal(18, 6)) as metric_value_ddi,
    sig.metric_name_grid,
    sig.metric_type_grid,
    cast(sig.metric_value_grid as decimal(18, 6)) as metric_value_grid,
    sig.metric_name_td,
    sig.metric_type_td,
    cast(sig.metric_value_td as decimal(18, 6)) as metric_value_td,
    -- NIOS feature adoption flags
    sig.anycast,
    sig.dhcp_enabled,
    sig.dns_over_https,
    sig.dns_overlay_for_r53,
    sig.dns_recursion_enabled as dns_recursion,
    sig.dns_secondary_authoritative_zones,
    sig.dnssec,
    sig.dtc_enabled as dtc,
    sig.extended_discovery_nmap,
    sig.grid_name,
    sig.grid_uuid,
    sig.ipam_discovery,
    sig.ipam_only,
    sig.member_model,
    sig.member_platform,
    sig.member_serial_number,
    sig.member_version,
    sig.ms_mgmt_enabled as ms_mgmt,
    sig.multi_master,
    sig.network_insight_enabled as network_insight,
    -- Additive helpers for safe aggregation of repeated measures: sum these flags together with a measure
    -- to count it once per account or per install base
    -- [LOW F23] Caveat: this flag can land on an order-only row (no install base). A filter that excludes that
    -- row loses the account measures. Recommended: an account-grain model for account-level measures.
    -- [MEDIUM L3] This flag only exists on INSTALL_BASE rows. fct_renewal_kickoff recomputes
    -- is_first_row_for_account across all record types so that accounts without install base also get one.
    case
        when row_number() over (
            partition by act.account_id
            order by trn.install_base_id, trn.order_line_id, trn.asset_id, trn.assetactionsource_id
        ) = 1 then 1 else 0
    end as is_first_row_for_account,
    case
        when
            trn.install_base_id is not null
            and row_number() over (
                partition by trn.install_base_id
                order by trn.order_line_id, trn.asset_id, trn.assetactionsource_id
            ) = 1
            then 1
        else 0
    end as is_first_row_for_install_base,

    -- === Metadata ===
    current_timestamp as edp_updated_at
-- [MEDIUM F3] Documented drop: this inner join (and the inner joins in fct_renewal_kickoff_case and
-- fct_renewal_kickoff_training_services) removes rows whose account is missing from dim_account.
-- Recommended: add a reconciliation test of the three facts against vw_renewal_kickoff_signal, or switch to a
-- left join if those rows must be kept (account_id would then be null on them).
from kickoff_account as act
inner join {{ ref('int_renewal_kickoff_install_base') }} as trn
    on act.account_id = trn.account_id
left join {{ ref('int_renewal_kickoff_order_line') }} as ord
    on trn.order_line_id = ord.order_line_id
-- Distributor and reseller come from the same account model as the account itself.
left join kickoff_account as dst
    on ord.distributor_id = dst.account_id
left join kickoff_account as rsl
    on ord.reseller_id = rsl.account_id
left join {{ ref('int_renewal_kickoff_asset_action') }} as aas
    on
        trn.assetactionsource_id = aas.assetactionsource_id
        and trn.asset_id = aas.asset_id
left join src_product as ib_prd
    on trn.ib_product_id = ib_prd.product_id
left join src_product as bndl_prd
    on trn.ib_bundle_product_id = bndl_prd.product_id
-- Asset of the install-base row (status, activation id, lifecycle dates).
left join src_asset as ast
    on trn.asset_id = ast.asset_id
-- SFDC-account signals come through the one-row-per-account summary.
left join {{ ref('vw_renewal_kickoff_signal_summary') }} as sig
    on act.account_id = sig.account_id
-- Keep the latest asset action source of each asset, plus every order line that has not ended yet.
where
    aas.latest_asset_action_source = 1
    or ord.end_date >= {{ as_of_date() }}
