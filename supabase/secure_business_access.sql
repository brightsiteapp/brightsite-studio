-- Who can read and save business records. Applied 2026-12-23; safe to run again.
-- This replaces the function definitions in admin_get_all_businesses.sql and upsert_business.sql.

create or replace function public.is_brightsite_admin() returns boolean
language sql stable as $$
  select coalesce(auth.role() = 'service_role', false)
      or coalesce(auth.role() = 'authenticated'
           and lower(auth.jwt() ->> 'email') in ('brightsiteapp@gmail.com', 'admin@brightsite.app'), false);
$$;

-- 1. Only the admin can list every customer.
create or replace function public.admin_get_all_businesses() returns setof public.businesses
language sql stable security definer set search_path = public
as $$
  select * from public.businesses b
  where public.is_brightsite_admin()
  order by b.updated_at desc nulls last;
$$;
revoke all on function public.admin_get_all_businesses() from public, anon;
grant execute on function public.admin_get_all_businesses() to authenticated, service_role;

-- 2. Fields only BrightSite sets. A customer's save keeps whatever is stored, so an old open tab
--    can't wipe a preview or payment that arrived since, and nobody can mark themselves as paid.
create or replace function public.protect_billing_fields() returns trigger
language plpgsql as $$
declare
  k text;
  old_data jsonb := '{}'::jsonb;
  locked text[] := array[
    'planActive', 'paymentFailed', 'stripeSubscriptionId',
    'domain', 'customDomain', 'domainRegistered', 'domainConnected', 'domainError', 'domainNameservers',
    'domainExternal', 'domainBoughtEarly', 'domainRenewalBilledFor',
    'demoUrl', 'previewUrl', 'demoUploaded', 'previewSent', 'demoReady', 'publishError'];
begin
  if auth.role() is null or auth.role() not in ('authenticated', 'anon') or public.is_brightsite_admin() then
    return new;
  end if;
  if tg_op = 'UPDATE' then old_data := coalesce(old.data, '{}'::jsonb); end if;
  new.data := coalesce(new.data, '{}'::jsonb);
  foreach k in array locked loop
    if old_data ? k then new.data := jsonb_set(new.data, array[k], old_data -> k);
    else new.data := new.data - k; end if;
  end loop;
  -- going live needs a paid plan
  if new.data ->> 'published' = 'true'
     and coalesce(old_data ->> 'published', '') <> 'true'
     and coalesce(new.data ->> 'planActive', '') <> 'true' then
    new.data := jsonb_set(new.data, '{published}', 'false'::jsonb);
  end if;
  return new;
end $$;
drop trigger if exists protect_billing_fields on public.businesses;
create trigger protect_billing_fields before insert or update on public.businesses
  for each row execute function public.protect_billing_fields();

-- 3. Saving: you must be signed in, and can only save your own business.
create or replace function public.upsert_business(
  p_id text, p_name text, p_user_id uuid, p_data jsonb, p_updated_at timestamptz
) returns jsonb
language plpgsql security definer set search_path = public
as $$
declare
  is_admin boolean := public.is_brightsite_admin();
  owner_id uuid := case when is_admin then p_user_id else auth.uid() end;
  existing businesses;
  result_row businesses;
begin
  if not is_admin and owner_id is null then
    raise exception 'Please log in again' using errcode = '42501';
  end if;

  select * into existing from businesses where id = p_id for update;
  if not found then
    insert into businesses (id, name, user_id, data, updated_at)
      values (p_id, p_name, owner_id, p_data, p_updated_at)
      returning * into result_row;
    return to_jsonb(result_row);
  end if;

  if not is_admin and existing.user_id is not null and existing.user_id <> owner_id then
    raise exception 'Permission denied: this business belongs to another account' using errcode = 'P0001';
  end if;

  update businesses
     set name = p_name, user_id = coalesce(existing.user_id, owner_id), data = p_data, updated_at = p_updated_at
   where id = p_id
   returning * into result_row;
  return to_jsonb(result_row);
end $$;
revoke all on function public.upsert_business(text, text, uuid, jsonb, timestamptz) from public, anon;
grant execute on function public.upsert_business(text, text, uuid, jsonb, timestamptz) to authenticated, service_role;

-- 4. Nothing on the site reads businesses, or changes stored images, without signing in.
drop policy if exists "anon read" on public.businesses;
drop policy if exists "anon reads all businesses" on public.businesses;
drop policy if exists "anon upload media" on storage.objects;
drop policy if exists "anon update media" on storage.objects;
drop policy if exists "anon delete media" on storage.objects;
