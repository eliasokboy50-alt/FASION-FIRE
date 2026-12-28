-- Premium eligibility is based only on delivered net product value
-- within a rolling seven-day window. Delivery charges are excluded.
create schema if not exists private;
revoke all on schema private from public, anon, authenticated;

drop trigger if exists grant_customer_premium_after_order_trigger on public.orders;
drop trigger if exists orders_weekly_premium_after_delivery on public.orders;
drop trigger if exists trg_refresh_customer_premium_from_delivered_orders on public.orders;

drop function if exists public.grant_customer_premium_after_order();
drop function if exists public.grant_weekly_premium_after_delivery();
drop function if exists public.refresh_customer_premium_from_delivered_orders();

create or replace function private.sync_customer_premium_on_delivery()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog
as $function$
declare
  v_weekly_net_product_spend numeric(12,2);
begin
  if new.status = 'delivered'
     and old.status is distinct from 'delivered'
     and new.user_id is not null then

    select coalesce(sum(greatest(coalesce(o.subtotal,0) - coalesce(o.discount_amount,0), 0)),0)
      into v_weekly_net_product_spend
      from public.orders o
     where o.user_id = new.user_id
       and o.status = 'delivered'
       and o.deleted_at is null
       and o.delivered_at is not null
       and o.delivered_at <= coalesce(new.delivered_at, now())
       and o.delivered_at >= coalesce(new.delivered_at, now()) - interval '7 days';

    if v_weekly_net_product_spend >= 1500 then
      insert into public.customer_profiles(user_id, full_name, premium_until, updated_at)
      values (new.user_id, '', now() + interval '365 days', now())
      on conflict (user_id) do update
        set premium_until = case
              when public.customer_profiles.premium_until is null
                or public.customer_profiles.premium_until <= now()
              then now() + interval '365 days'
              else public.customer_profiles.premium_until
            end,
            updated_at = now();
    end if;
  end if;
  return new;
end;
$function$;

create trigger orders_premium_after_delivery
after update of status on public.orders
for each row
execute function private.sync_customer_premium_on_delivery();
