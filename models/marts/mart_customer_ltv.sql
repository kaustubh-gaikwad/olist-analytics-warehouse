 with customer_value as (
    select
        customer_unique_id,
        count(distinct order_id) as order_count,
        sum(order_revenue)       as total_revenue,
        max(purchased_at)        as last_order_at
    from {{ ref('fct_orders') }}
    where customer_unique_id is not null
      and order_revenue is not null
    group by 1
),
tiered as (
    select
        *,
        ntile(5) over (order by total_revenue desc) as ltv_tier
    from customer_value
)
select
    ltv_tier,
    count(*)                                          as customers,
    round(sum(total_revenue), 2)                      as tier_revenue,
    round(avg(total_revenue), 2)                      as avg_revenue_per_customer,
    round(100.0 * sum(total_revenue)
          / sum(sum(total_revenue)) over (), 2)       as pct_of_total_revenue
from tiered
group by 1
order by 1