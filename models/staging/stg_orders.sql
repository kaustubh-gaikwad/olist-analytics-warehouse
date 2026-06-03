with source as (
       select * from {{ source('raw', 'orders') }}
   ),
   renamed as (
       select
           order_id,
           customer_id,
           lower(order_status)                       as order_status,
           order_purchase_timestamp                  as purchased_at,
           order_delivered_customer_date             as delivered_at,
           order_estimated_delivery_date             as estimated_delivery_at,
           datediff('day', order_purchase_timestamp,
                    order_delivered_customer_date)   as delivery_days,
           case
             when order_delivered_customer_date
                  > order_estimated_delivery_date then true
             else false
           end                                       as is_late_delivery
       from source
       where order_status = 'delivered'
   )
   select * from renamed