 with orders as (
    select * from {{ ref('stg_orders') }}
),
customers as (
    select customer_id, customer_unique_id
    from {{ ref('stg_customers') }}
),
items as (
    select
        order_id,
        sum(price)         as order_revenue,
        sum(freight_value) as order_freight,
        count(*)           as item_count
    from {{ ref('stg_order_items') }}
    group by 1
),
reviews as (
    select
        order_id,
        avg(review_score) as review_score
    from {{ ref('stg_order_reviews') }}
    group by 1
)
select
    date_trunc('month', purchased_at)::date as purchase_month,
    o.order_id,
    o.customer_id,
    c.customer_unique_id,
    o.purchased_at,
    o.delivery_days,
    o.is_late_delivery,
    i.order_revenue,
    i.order_freight,
    i.item_count,
    r.review_score
from orders o
left join customers c on o.customer_id = c.customer_id
left join items     i on o.order_id    = i.order_id
left join reviews   r on o.order_id    = r.order_id