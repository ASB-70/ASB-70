-- 📸 صور وفيديو المادة (سام 2026-12-31): مكان الفيديو. الصور الزيادة بتضل بـ prodimg/m/.
-- خاص: بيشوفه المدير والموظفين بس، والرفع للمدير بس. ما في حذف ولا استبدال. المتجر ما إله وصول.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('prodvid', 'prodvid', false, 15728640, array['video/mp4'])
on conflict (id) do nothing;
do $$ begin
  if not exists (select 1 from pg_policies where schemaname = 'storage' and policyname = 'prodvid_read') then
    create policy prodvid_read on storage.objects for select to authenticated
      using (bucket_id = 'prodvid' and ((select public.acc_is_owner()) or (select public.acc_is_seller()) or (select public.acc_is_viewer())));
  end if;
  if not exists (select 1 from pg_policies where schemaname = 'storage' and policyname = 'prodvid_insert') then
    create policy prodvid_insert on storage.objects for insert to authenticated
      with check (bucket_id = 'prodvid' and (select public.acc_is_owner()));
  end if;
end $$;
-- صور المتجر الزيادة: سطر بجدول pub_imgs كوده '~<كود المادة>' وقيمته لائحة عناوين الصور (JSON). المتجر بيطلبه بس لما الزبون يفتح المادة.
