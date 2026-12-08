-- Up to five photos and a description on a part (migration 20261208000000).
-- Run with supabase/tests/run.sh.
\set ON_ERROR_STOP on
\set QUIET on
\o /dev/null

insert into auth.users (id, phone, is_anonymous) values
  ('00000000-0000-0000-0000-000000002fa1', '254700001701', false), -- store A owner
  ('00000000-0000-0000-0000-000000002fb1', '254700001711', false), -- store B owner
  ('00000000-0000-0000-0000-000000002fc1', '254700001721', false), -- mechanic (buyer)
  ('00000000-0000-0000-0000-000000002ff1', '254700001729', false); -- admin
insert into public.profiles (id, role) values ('00000000-0000-0000-0000-000000002ff1', 'admin');

create function pg_temp.as_user(p uuid) returns void language sql as $$
  select set_config('test.uid', coalesce(p::text, ''), false);
$$;
create function pg_temp.check(ok boolean, what text) returns void language plpgsql as $$
begin
  if ok is not true then raise exception 'FAIL: %', what; end if;
end $$;
create function pg_temp.refused(stmt text, what text) returns void language plpgsql as $$
begin
  begin
    execute stmt;
  exception when others then
    return;
  end;
  raise exception 'FAIL: %', what;
end $$;

select pg_temp.as_user('00000000-0000-0000-0000-000000002ff1');
set role authenticated;
create temp table ids as
select public.admin_create_shop('Thika Spares', '0700001701', 'Thika', -1.03, 37.07, '0700001701') as a,
       public.admin_create_shop('Ruiru Spares', '0700001711', 'Ruiru', -1.15, 36.96, '0700001711') as b,
       public.admin_create_provider('mobile_mechanic', 'Thika Mobile', '0700001721', 'Thika',
         -1.03, 37.08, '0700001721') as mech;
select public.admin_set_check((select mech from ids), 'identity', true);
select public.admin_set_status((select mech from ids), 'approved');
reset role;
grant select on ids to authenticated;
update public.memberships set user_id = u.id from auth.users u
 where u.phone = memberships.phone and memberships.phone like '2547000017%';
insert into storage.buckets (id, name, public) values ('parts', 'parts', false) on conflict do nothing;

-- Store A lists a part with three photos and a description.
select pg_temp.as_user('00000000-0000-0000-0000-000000002fa1');
set role authenticated;
create temp table part as
with p as (
  insert into public.parts_listings (shop_id, title, price_kes, stock_qty, category, photo_paths, description)
  values ((select a from ids), 'Shock absorber, rear', 5200, 4, 'suspension',
          array['shops/' || (select a from ids) || '/x/1.jpg',
                'shops/' || (select a from ids) || '/x/2.jpg',
                'shops/' || (select a from ids) || '/x/3.jpg'],
          '  Genuine KYB, pair available.  ')
  returning id
) select id from p;

-- 1. The first photo is the cover; the description is trimmed.
select pg_temp.check((select photo_path = photo_paths[1] and cardinality(photo_paths) = 3
                        and description = 'Genuine KYB, pair available.'
                        from public.parts_listings where id = (select id from part)), 'cover and description');

-- 2. Reordering changes the cover; taking every photo off clears it.
update public.parts_listings
   set photo_paths = array[photo_paths[3], photo_paths[1]]
 where id = (select id from part);
select pg_temp.check((select photo_path like '%/3.jpg' and cardinality(photo_paths) = 2
                        from public.parts_listings where id = (select id from part)), 'new cover');
update public.parts_listings set photo_paths = '{}', description = '  ' where id = (select id from part);
select pg_temp.check((select photo_path is null and description is null
                        from public.parts_listings where id = (select id from part)), 'no photos, no description');

-- 3. An older app that sets only photo_path still gets one photo.
update public.parts_listings set photo_path = 'shops/' || (select a from ids) || '/x/old'
 where id = (select id from part);
select pg_temp.check((select photo_paths = array[photo_path]
                        from public.parts_listings where id = (select id from part)), 'old app photo');

-- 4. No more than five photos, no empty slots, no description over 1,000 letters.
select pg_temp.refused($$ update public.parts_listings
   set photo_paths = array(select 'shops/' || (select a from ids) || '/x/' || g || '.jpg' from generate_series(1, 6) g)
 where id = (select id from part) $$, 'six photos');
select pg_temp.refused($$ update public.parts_listings
   set photo_paths = array['shops/' || (select a from ids) || '/x/1.jpg', null]
 where id = (select id from part) $$, 'empty photo slot');
select pg_temp.refused($$ update public.parts_listings set description = repeat('a', 1001)
 where id = (select id from part) $$, 'long description');

-- 5. Every photo must be in the store's own folder.
select pg_temp.refused($$ update public.parts_listings
   set photo_paths = array['shops/' || (select a from ids) || '/x/1.jpg', 'shops/' || (select b from ids) || '/y.jpg']
 where id = (select id from part) $$, 'photo from another store');
select pg_temp.refused($$ update public.parts_listings
   set photo_paths = array['shops/' || (select a from ids) || '/../' || (select b from ids) || '/y.jpg']
 where id = (select id from part) $$, 'climbing out of the folder');
select pg_temp.refused($$ insert into public.parts_listings (shop_id, title, price_kes, photo_paths)
   values ((select a from ids), 'Wiper blade', 600, array['elsewhere/z.jpg']) $$, 'photo outside shops');

-- 6. A store deletes its own photo files, not another store's.
reset role;
insert into storage.objects (bucket_id, name) values
  ('parts', 'shops/' || (select a from ids) || '/x/1.jpg'),
  ('parts', 'shops/' || (select b from ids) || '/y.jpg');
set role authenticated;
delete from storage.objects where bucket_id = 'parts';
reset role;
select pg_temp.check((select count(*) = 1 and bool_and(name like '%/y.jpg') from storage.objects
                       where bucket_id = 'parts'), 'deleted only its own photo');

-- 7. A buyer reads the photos and description; cannot change them.
update public.parts_listings
   set photo_paths = array['shops/' || (select a from ids) || '/x/1.jpg', 'shops/' || (select a from ids) || '/x/2.jpg'],
       description = 'Genuine KYB.'
 where id = (select id from part);
select pg_temp.as_user('00000000-0000-0000-0000-000000002fc1');
set role authenticated;
select pg_temp.check((select cardinality(photo_paths) = 2 and description = 'Genuine KYB.'
                        from public.parts_listings where id = (select id from part)), 'buyer reads photos');
update public.parts_listings set description = 'Fake' where id = (select id from part);
reset role;
select pg_temp.check((select description = 'Genuine KYB.' from public.parts_listings
                       where id = (select id from part)), 'buyer changed description');

\o
\echo 'part photos: all checks passed'
