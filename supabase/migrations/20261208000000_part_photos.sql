-- Parts get up to five photos and a description.
--
-- photo_paths is the photos in the order the store chose; the first is the
-- cover. photo_path stays as that cover, so lists, search and older apps keep
-- working without change: a trigger keeps the two in step.

alter table public.parts_listings
  add column photo_paths text[] not null default '{}',
  add column description text;

update public.parts_listings
   set photo_paths = array[photo_path]
 where photo_path is not null and photo_paths = '{}';

alter table public.parts_listings
  add constraint parts_listings_photos_max
    check (cardinality(photo_paths) <= 5 and array_position(photo_paths, null) is null),
  add constraint parts_listings_description_len
    check (description is null or length(description) <= 1000);

-- The cover is the first photo. An app that only sets photo_path (from before
-- this change) still gets a one-photo list.
create or replace function public.parts_listings_cover()
returns trigger language plpgsql as $$
begin
  if cardinality(new.photo_paths) = 0 and new.photo_path is not null
     and (tg_op = 'INSERT' or new.photo_path is distinct from old.photo_path) then
    new.photo_paths := array[new.photo_path];
  end if;
  new.photo_path := new.photo_paths[1];
  new.description := nullif(trim(new.description), '');
  return new;
end;
$$;
create trigger parts_listings_cover before insert or update on public.parts_listings
  for each row execute function public.parts_listings_cover();

-- Every photo must sit in the store's own folder.
create or replace function public.part_photos_ok(p_shop uuid, p_paths text[])
returns boolean language sql immutable as $$
  select coalesce(bool_and(p like 'shops/' || p_shop::text || '/%' and p not like '%..%'), true)
    from unnest(p_paths) p;
$$;

alter policy listings_shop_insert on public.parts_listings
  with check (public.is_shop_member(shop_id)
              and (photo_path is null or photo_path like 'shops/' || shop_id::text || '/%')
              and public.part_photos_ok(shop_id, photo_paths));
alter policy listings_shop_update on public.parts_listings
  using (public.is_shop_member(shop_id))
  with check (public.is_shop_member(shop_id)
              and (photo_path is null or photo_path like 'shops/' || shop_id::text || '/%')
              and public.part_photos_ok(shop_id, photo_paths));

-- A store can delete the photos it took off a part.
create policy parts_photo_delete on storage.objects for delete to authenticated
  using (bucket_id = 'parts' and (public.is_shop_member_path(name) or public.is_admin()));
