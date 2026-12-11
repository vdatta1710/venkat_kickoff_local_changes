{{ config(
    materialized = 'table',
    schema = 'finance',
    tags = ['gold', 'fact', 'renewals', 'kickoff']
) }}

-- Renewal Kickoff fact: stacks the three record-type facts (install base, case, training and
-- services) and keeps the column layout the Tableau workbook reads. dbt_utils.union_relations
-- adds every column a record type does not have as a typed NULL (types come from the fact that
-- has the column). The final select lists every column by name so that a new column in one of
-- the three facts does not reach this table by accident; add it here on purpose. The typed-null
-- placeholder columns at the end have no source yet and stay until BI confirms they are not used.
-- Filter on record_type to pick the grain: INSTALL_BASE, CASE or TRAINING_SERVICES.
-- Code review (Medium and Low items) changes are tagged [MEDIUM Fx] / [LOW Fx] in the comments.
--
-- CODE REVIEW CHANGE LOG (IDs and wording from Renewals_KickOff_Code_Review.html)
-- Fixed in this file:
--   [MEDIUM L3]  Only INSTALL_BASE rows can carry is_first_row_for_account; 3,415 of 12,773 accounts have case/training
--                rows but no install base. Fix: choose the first row across all record types (done), and test that
--                every account has exactly one first row (test still to add in YAML).
--   [LOW F22]    Redundant re-casts removed (cost_per_case, qty, training_services_book_amount).
-- Documented only (fix is outside this file):
--   [MEDIUM F4 / LOW L5] qty and ratio types now come from the facts: quantities (38,6), ratios (18,6); update YAML.
--   [MEDIUM F6]  Keep arm tests, add one union row-count test.
--   [MEDIUM F5 / H7 / H8] Surrogate row key as primary entity; rename entity case to case_record.
--   [LOW F24]    17 typed-null placeholder columns (recieved_from misspelled): set a removal date and ticket.
-- [MEDIUM F6] Recommended (YAML): keep the grain tests on the three arms, drop the duplicate union grain tests
-- and add one row-count test: union rows = sum of the three facts.
-- [MEDIUM F5 / H7 / H8] Recommended (YAML): add a row-level surrogate key as primary entity and rename the
-- entity `case` (reserved word) to case_record.

with unioned as (
    {{ dbt_utils.union_relations(
        relations = [
            ref('fct_renewal_kickoff_install_base'),
            ref('fct_renewal_kickoff_case'),
            ref('fct_renewal_kickoff_training_services')
        ],
        source_column_name = none
    ) }}
)

select
    -- === Primary Keys ===
    unioned.record_type,
    unioned.account_id,
    unioned.install_base_id,
    unioned.asset_id,
    unioned.ib_product_id,
    unioned.order_line_id,
    unioned.assetactionsource_id,
    unioned.bundle_id,
    -- === Business Fields ===
    -- Install-base attributes (INSTALL_BASE rows)
    unioned.install_base_type,
    unioned.install_base_name,
    unioned.sku,
    unioned.ib_product_family,
    unioned.ib_product_name,
    unioned.ib_product_generation,
    unioned.install_date,
    unioned.maintenance_start_date,
    unioned.maintenance_end_date,
    unioned.serial_number,
    unioned.serial_number_new,
    unioned.status,
    unioned.install_base_end_of_sale_date,
    unioned.install_base_end_of_support_date,
    -- Effective lifecycle dates: install-base product, otherwise the bundle product
    unioned.end_of_sale_date_effective,
    unioned.end_of_support_date_effective,
    unioned.virtual_machine_flag,
    -- Order partners
    unioned.distributor_name,
    unioned.reseller_name,
    unioned.latest_asset_action_source_flag,
    unioned.last_refreshed,
    -- Order attributes
    unioned.order_number,
    unioned.order_type,
    unioned.fin_order_number,
    unioned.po_number,
    unioned.order_start_date,
    unioned.order_end_date,
    unioned.product_code,
    -- Bundle host product
    unioned.bundle_name,
    unioned.bundle_product_code,
    unioned.bundle_product_name,
    unioned.bundle_finance_product_category,
    -- Asset attributes
    unioned.asset_status,
    unioned.asset_activation_id,
    unioned.activation_id_or_serial_number,
    unioned.asset_lifecycle_start_date,
    unioned.asset_lifecycle_end_date,
    unioned.ib_start_date,
    unioned.ib_end_date,
    -- Latest signal dates of the account
    unioned.latest_case_date,
    unioned.latest_training_services_date,
    unioned.latest_closed_won_opportunity_date,
    unioned.latest_token_usage_date,
    -- === Measures ===
    -- Quantities
    unioned.install_base_qty,
    unioned.install_base_qty_1,
    unioned.install_base_unassigned_qty,
    unioned.install_base_unassigned_qty_1,
    unioned.order_quantity,
    unioned.licensed_quantity,
    unioned.ib_bundle_install_base_qty,
    -- Account-level signal counts (repeated per account, not additive)
    unioned.case_count,
    unioned.open_case_count,
    unioned.training_services_order_line_count,
    unioned.closed_won_opportunity_count,
    -- Token usage windows
    unioned.token_reporting_12m,
    unioned.token_management_12m,
    unioned.token_reporting_daily_max_12m,
    unioned.token_reporting_months_avg_3m,
    unioned.token_management_daily_max_12m,
    unioned.token_management_months_avg_3m,
    unioned.token_protocol_server_current,
    -- HG Insights cloud intensity
    unioned.hg_aws_intensity,
    unioned.hg_azure_intensity,
    unioned.hg_gcp_intensity,
    -- Business value, token detail and engineering metrics (signal summary)
    unioned.annual_benefit,
    unioned.annual_cost_reduction,
    unioned.anycast,
    unioned.category,
    unioned.daily_tokens_max_query9,
    unioned.daily_tokens_max_management,
    unioned.dhcp_enabled,
    unioned.dns_over_https,
    unioned.dns_overlay_for_r53,
    unioned.dns_recursion,
    unioned.dns_secondary_authoritative_zones,
    unioned.dnssec,
    unioned.dtc,
    unioned.extended_discovery_nmap,
    unioned.grid_name,
    unioned.grid_uuid,
    unioned.intensity,
    unioned.ipam_discovery,
    unioned.ipam_only,
    unioned.management_tokens,
    unioned.member_model,
    unioned.member_platform,
    unioned.member_serial_number,
    unioned.member_version,
    unioned.metric_name_ddi,
    unioned.metric_name_grid,
    unioned.metric_name_td,
    unioned.metric_type_ddi,
    unioned.metric_type_grid,
    unioned.metric_type_td,
    unioned.metric_value_ddi,
    unioned.metric_value_grid,
    unioned.metric_value_td,
    unioned.months_avg,
    unioned.months_avg_query18,
    unioned.months_avg_servers,
    unioned.ms_mgmt,
    unioned.multi_master,
    unioned.network_insight,
    unioned.object_type,
    unioned.opportunity_close_date,
    unioned.opportunity_id,
    unioned.opportunity_name,
    unioned.tokens_rpt,
    unioned.with_infoblox,
    unioned.without_infoblox,
    unioned.hg_insights_vendor,
    unioned.hg_insights_product,
    -- Signal summary: month stamps, opportunity partners and identity
    unioned.timestamp_month_management,
    unioned.timestamp_month_reporting,
    unioned.reseller_name_opp,
    unioned.distributor_name_opp,
    unioned.sfdc_account_id,
    -- Protocol-server fields
    unioned.timestamp_day,
    unioned.uddi_server_type,
    unioned.type,
    unioned.monthly_tokens_max,
    -- Grid, member and collection dates
    unioned.warehoused_at,
    unioned.collected_date_td,
    unioned.collected_date_ddi,
    unioned.collected_date_grid,
    unioned.daily_tokens_max_reporting,
    -- NIOS feature adoption and grid identifiers
    unioned.opportunity_stage,
    unioned.is_extrapolated,
    unioned.dns_primary_authoritative,
    unioned.dns_secondary_authoritative,
    unioned.grid_id,
    unioned.member_id,
    unioned.collected_at,
    unioned.curated_at,
    unioned.adopted_flg,
    unioned.feature,
    -- Account and territory attributes
    unioned.territory_id,
    unioned.preferred_partner_id,
    unioned.reporting_customer_name,
    unioned.account_name,
    unioned.sales_rep,
    unioned.email,
    unioned.sales_designation,
    unioned.industry,
    unioned.cust_since_dt,
    unioned.customer_until_date,
    unioned.uber_ultimate_name,
    unioned.uber_ultimate_industry,
    unioned.account_geo,
    unioned.account_region,
    unioned.sales_play,
    unioned.uu_employee_total,
    unioned.rcn_employee_count,
    unioned.login_id,
    unioned.usr_name,
    unioned.email_id,
    unioned.cdr_user_name,
    unioned.cdr_email,
    unioned.sa_user_name,
    unioned.sa_email,
    -- Additive helpers for safe aggregation of repeated measures
    -- [MEDIUM L3] Recomputed across all record types. The install-base fact can only flag INSTALL_BASE rows, so
    -- accounts with only case / training rows (about 27% of accounts) never had a first row and were dropped by
    -- any metric filtered on is_first_row_for_account = 1. INSTALL_BASE rows sort first, so accounts that have
    -- install base keep the flag on the same row as before.
    -- Recommended test: every account_id has exactly one row with is_first_row_for_account = 1.
    case
        when row_number() over (
            partition by unioned.account_id
            order by
                case unioned.record_type when 'INSTALL_BASE' then 1 when 'CASE' then 2 else 3 end,
                unioned.install_base_id,
                unioned.order_line_id,
                unioned.asset_id,
                unioned.assetactionsource_id,
                unioned.case_id,
                unioned.order_num,
                unioned.product_cd
        ) = 1 then 1 else 0
    end as is_first_row_for_account,
    unioned.is_first_row_for_install_base,
    unioned.as_of_date,
    -- Case attributes (CASE rows)
    unioned.ib_account_id,
    unioned.case_contact_name,
    unioned.case_id,
    unioned.case_number,
    unioned.case_origin,
    unioned.case_owner_name,
    unioned.case_status,
    unioned.case_subject,
    unioned.severity,
    unioned.case_created_date,
    unioned.case_created_timestamp,
    unioned.entitlement_name,
    -- [LOW F22] Redundant re-casts removed here and below: the facts already cast cost_per_case, qty and
    -- training_services_book_amount, and union_relations keeps those types.
    unioned.cost_per_case,
    -- Training and services attributes (TRAINING_SERVICES rows)
    unioned.book_date,
    unioned.fpc,
    unioned.product_cd,
    unioned.product_family,
    unioned.product_group,
    unioned.product_name,
    unioned.order_num,
    unioned.finance_order_number,
    unioned.purchase_order_num,
    unioned.qty,
    unioned.training_services_book_amount,
    -- Columns of the original Tableau layout that have no source in any earlier model yet
    -- (engineering feature values and grid details). Kept as typed nulls for the column
    -- contract; drop them once BI confirms they are not used.
    -- [LOW F24] Recommended: set a removal date and ticket for these 17 placeholders and fix the spelling of
    -- recieved_from (received_from) when it is dropped or renamed. Dropping them also shortens the YAML (F13).
    cast(null as bigint) as asset_count,
    cast(null as string) as asset_type,
    cast(null as date) as count_date,
    cast(null as date) as collected_date,
    cast(null as string) as dhcp_fingerprinting,
    cast(null as string) as dhcp_ipv6_lease_affinity,
    cast(null as string) as dhcp_recycle_leases,
    cast(null as string) as dns_anycast,
    cast(null as string) as dns_custom_root_name_servers,
    cast(null as string) as dns_primary_authoritative_zones,
    cast(null as string) as dns_scavenging,
    cast(null as string) as grid_collector_enable_registration,
    cast(null as string) as grid_geo_org,
    cast(null as string) as grid_member_addr,
    cast(null as timestamp) as max_warehoused_at,
    cast(null as string) as recieved_from,
    cast(null as string) as role_cd,

    -- === Metadata ===
    current_timestamp as edp_updated_at
from unioned
