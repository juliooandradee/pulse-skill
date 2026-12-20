-- Official Insights for publication jobs and pulse_reel_jobs. Rolls back.
begin;
select set_config('test.pulse.owner',(select owner_id::text from public.pulse_workspaces where handle='perfil.exemplo'),true);
select set_config('test.pulse.julio',(select id::text from public.pulse_editorial_accounts where account_key='principal'),true);
select set_config('request.jwt.claims','{"role":"service_role"}',true);

create table if not exists public.pulse_reel_jobs (
 id uuid primary key default gen_random_uuid(),
 account_id uuid not null,
 title text not null default 'Reel de teste',
 caption text not null default 'Legenda',
 video_path text not null default 'reel.mp4',
 state text not null,
 container_id text,
 media_id text,
 permalink text,
 published_at timestamptz,
 last_error text,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);

do $$
begin
 if not exists (
  select 1 from pg_constraint
  where conrelid='public.pulse_media_insights'::regclass
    and conname='pulse_media_insights_reel_job_id_fkey') then
  alter table public.pulse_media_insights
   add constraint pulse_media_insights_reel_job_id_fkey
   foreign key (reel_job_id) references public.pulse_reel_jobs(id) on delete set null;
 end if;
end $$;

set local role service_role;
do $$ begin
 perform public.pulse_meta_save_connection(current_setting('test.pulse.julio')::uuid,current_setting('test.pulse.owner')::uuid,'17841400000000021','perfil.exemplo','token-de-teste-com-mais-de-20','{instagram_basic,instagram_content_publish,instagram_manage_insights,pages_show_list,pages_read_engagement,business_management}',now()+interval '60 days');
end $$;
reset role;

insert into public.pulse_publication_jobs(id,post_id,account_id,revision,scheduled_at,assets,state,media_type,caption,media_id,permalink,published_at,created_by)
values
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',null,current_setting('test.pulse.julio')::uuid,1,now(),'[{"path":"x/instagram/aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa/slide-01.jpg"}]'::jsonb,'published','image','Fila sem rascunho','18131832821310264','https://www.instagram.com/p/fila/',now()-interval '2 hours',current_setting('test.pulse.owner')::uuid);

insert into public.pulse_reel_jobs(id,account_id,state,media_id,permalink,published_at)
values
 ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',current_setting('test.pulse.julio')::uuid,'published','18660131416019317','https://www.instagram.com/reel/Dg-77_CBVin/',now()-interval '1 hour');

set local role service_role;
do $$
declare due record; n integer:=0; saw_reel boolean:=false; saw_queue boolean:=false;
begin
 for due in select * from public.pulse_insights_due(10) loop
  n:=n+1;
  if due.media_id='18660131416019317' then saw_reel:=true; if due.job_id<>'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb' then raise exception 'Reel job id mismatch'; end if; if due.media_type<>'reel' then raise exception 'Reel media type missing'; end if; end if;
  if due.media_id='18131832821310264' then saw_queue:=true; if due.job_id<>'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa' then raise exception 'Publication job id mismatch'; end if; end if;
 end loop;
 if not saw_reel then raise exception 'Published reel missing from insights due'; end if;
 if not saw_queue then raise exception 'Publication job missing from insights due'; end if;
 if n<2 then raise exception 'Insights due did not return both sources'; end if;
 perform public.pulse_insights_save('18660131416019317',current_setting('test.pulse.julio')::uuid,'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','reel','https://www.instagram.com/reel/Dg-77_CBVin/',21,3,1,4,8,55,'{"reach":21}'::jsonb,null);
 if (select job_id from public.pulse_media_insights where media_id='18660131416019317') is not null then raise exception 'Reel insight stored a publication job id'; end if;
 if (select reel_job_id from public.pulse_media_insights where media_id='18660131416019317')<>'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb' then raise exception 'Reel job id not stored'; end if;
 if (select plays from public.pulse_media_insights where media_id='18660131416019317')<>55 then raise exception 'Reel plays not stored'; end if;
 perform public.pulse_insights_save('18131832821310264',current_setting('test.pulse.julio')::uuid,'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','image','https://www.instagram.com/p/fila/',11,2,1,3,4,null,'{"reach":11}'::jsonb,null);
 if (select job_id from public.pulse_media_insights where media_id='18131832821310264')<>'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa' then raise exception 'Publication insight lost job id'; end if;
 if (select reel_job_id from public.pulse_media_insights where media_id='18131832821310264') is not null then raise exception 'Publication insight stored a reel job id'; end if;
end $$;
reset role;

set local role anon;
do $$ begin
 begin perform 1 from public.pulse_media_insights; raise exception 'anon read insights';
 exception when insufficient_privilege then null; end;
end $$;
reset role;
rollback;
select 'insights-reels: ok' as result;
