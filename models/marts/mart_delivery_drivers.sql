 select
    is_late_delivery,
    count(*)                                  as orders,
    round(avg(review_score), 2)               as avg_review_score,
    round(avg(delivery_days), 1)              as avg_delivery_days,
    round(avg(order_revenue), 2)              as avg_order_value
from {{ ref('fct_orders') }}
where review_score is not null
group by 1