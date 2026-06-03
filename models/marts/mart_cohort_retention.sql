 with customer_orders as (
    select
        customer_unique_id,
        order_id,
        purchased_at,
        is_late_delivery,
        row_number() over (
            partition by customer_unique_id order by purchased_at
        ) as order_seq,
        date_trunc('month', min(purchased_at) over (
            partition by customer_unique_id
        )) as cohort_month
    from {{ ref('fct_orders') }}
    where customer_unique_id is not null
),
first_orders as (
    select customer_unique_id, is_late_delivery as first_order_late
    from customer_orders
    where order_seq = 1
),
flagged as (
    select
        co.customer_unique_id,
        co.cohort_month,
        fo.first_order_late,
        max(case when co.order_seq >= 2 then 1 else 0 end) as did_repeat
    from customer_orders co
    join first_orders fo on co.customer_unique_id = fo.customer_unique_id
    group by 1, 2, 3
)
select
    cohort_month,
    first_order_late,
    count(*)                                            as customers,
    sum(did_repeat)                                     as repeat_customers,
    round(100.0 * sum(did_repeat) / count(*), 2)        as repeat_rate_pct
from flagged
group by 1, 2
order by 1, 2