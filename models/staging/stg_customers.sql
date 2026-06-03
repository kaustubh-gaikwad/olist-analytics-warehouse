with source as (
    select * from {{ source('raw', 'customers') }}
)
select
    customer_id,
    customer_unique_id,
    customer_city,
    customer_state
from source