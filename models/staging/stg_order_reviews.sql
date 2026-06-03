with source as (
    select * from {{ source('raw', 'order_reviews') }}
)
select
    review_id,
    order_id,
    review_score
from source