 with customer_orders as (
    select
        customer_unique_id,
        order_id,
        purchased_at,
        is_late_delivery,
        row_number() over (
            partition by customer_unique_id
            order by purchased_at
        ) as order_seq
    from {{ ref('fct_orders') }}
),
first_orders as (
    select
        customer_unique_id,
        is_late_delivery as first_order_late
    from customer_orders
    where order_seq = 1
)
select
    co.customer_unique_id,
    fo.first_order_late,
    max(case when co.order_seq >= 2 then 1 else 0 end) as did_repeat
from customer_orders co
join first_orders fo
    on co.customer_unique_id = fo.customer_unique_id
group by 1, 2