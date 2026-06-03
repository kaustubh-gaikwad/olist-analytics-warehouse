with products as (
    select * from {{ source('raw', 'products') }}
),
translation as (
    select * from {{ source('raw', 'product_category_translation') }}
)
select
    p.product_id,
    p.product_category_name,
    t.product_category_name_english as category_english
from products p
left join translation t
    on p.product_category_name = t.product_category_name