-- Product soft-delete / trash support.
alter table public.products
  add column if not exists deleted_at timestamptz null;

-- Permanent deletion is restricted to admins and preserves order item snapshots.
create or replace function public.permanently_delete_product(p_product_id uuid)
returns void
language plpgsql
security invoker
set search_path = pg_catalog, public
as $function$
begin
  if auth.uid() is null
     or coalesce(auth.jwt() -> 'app_metadata' ->> 'role', '') <> 'admin' then
    raise exception 'শুধু অ্যাডমিন স্থায়ীভাবে পণ্য ডিলিট করতে পারবেন';
  end if;

  update public.order_items
     set product_id = null
   where product_id = p_product_id;

  delete from public.products
   where id = p_product_id
     and deleted_at is not null;

  if not found then
    raise exception 'ট্র্যাশে থাকা পণ্যটি পাওয়া যায়নি';
  end if;
end;
$function$;

revoke all on function public.permanently_delete_product(uuid) from public, anon;
grant execute on function public.permanently_delete_product(uuid) to authenticated;
