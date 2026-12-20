-- Skip publication jobs without an editorial draft, collect official Insights
-- for published pulse_reel_jobs, and keep pulse_publication_jobs collection intact.
-- Safe to run twice. Does not write gravity_* tables. Does not create pulse_reel_jobs.

do $$
declare sch text;
begin
 if exists (
  select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace
  where n.nspname='gravity_private' and c.relname='pulse_meta_connections' and c.relkind='r') then
  sch:='gravity_private';
 elsif to_regclass('pulse_private.pulse_meta_connections') is not null then
  sch:='pulse_private';
 else
  raise exception 'Conexão Meta do Pulse não encontrada. Aplique as migrações anteriores.';
 end if;
 perform set_config('pulse.private_schema',sch,false);
end $$;

alter table public.pulse_media_insights add column if not exists reel_job_id uuid;

do $$
begin
 if to_regclass('public.pulse_reel_jobs') is not null
    and not exists (
     select 1 from pg_constraint
     where conrelid='public.pulse_media_insights'::regclass
       and conname='pulse_media_insights_reel_job_id_fkey') then
  alter table public.pulse_media_insights
   add constraint pulse_media_insights_reel_job_id_fkey
   foreign key (reel_job_id) references public.pulse_reel_jobs(id) on delete set null;
 end if;
end $$;

create index if not exists pulse_media_insights_reel_job_idx
 on public.pulse_media_insights(reel_job_id)
 where reel_job_id is not null;

create or replace function public.pulse_insights_save(p_media_id text,p_account uuid,p_job uuid,p_type text,p_permalink text,p_reach bigint,p_saves bigint,p_shares bigint,p_comments bigint,p_likes bigint,p_plays bigint,p_raw jsonb,p_error text) returns void
language plpgsql security definer set search_path='' as $$
declare post uuid; publication_job uuid; reel_job uuid;
begin
 if p_media_id is null or p_media_id !~ '^[0-9]{5,40}$' then raise exception 'Mídia inválida.';end if;
 if p_type not in ('image','carousel','reel') then raise exception 'Tipo inválido.';end if;
 if p_job is not null then
  select j.id,j.post_id into publication_job,post from public.pulse_publication_jobs j where j.id=p_job;
  if publication_job is null and to_regclass('public.pulse_reel_jobs') is not null then
   execute 'select r.id from public.pulse_reel_jobs r where r.id=$1' into reel_job using p_job;
  end if;
 end if;
 insert into public.pulse_media_insights as i(media_id,account_id,job_id,reel_job_id,media_type,permalink,reach,saves,shares,comments,likes,plays,raw,collected_at,last_error)
 values(p_media_id,p_account,publication_job,reel_job,p_type,p_permalink,p_reach,p_saves,p_shares,p_comments,p_likes,p_plays,coalesce(p_raw,'{}'::jsonb),now(),left(p_error,500))
 on conflict (media_id) do update set account_id=excluded.account_id,
  job_id=coalesce(excluded.job_id,i.job_id),
  reel_job_id=coalesce(excluded.reel_job_id,i.reel_job_id),
  media_type=excluded.media_type,
  permalink=coalesce(excluded.permalink,i.permalink),reach=coalesce(excluded.reach,i.reach),saves=coalesce(excluded.saves,i.saves),
  shares=coalesce(excluded.shares,i.shares),comments=coalesce(excluded.comments,i.comments),likes=coalesce(excluded.likes,i.likes),
  plays=coalesce(excluded.plays,i.plays),raw=i.raw||excluded.raw,collected_at=now(),last_error=excluded.last_error;
 if post is not null then
  insert into public.pulse_post_outcomes(post_id,account_id,metrics,collected_at)
  values(post,p_account,jsonb_build_object('instagram',jsonb_strip_nulls(jsonb_build_object('reach',p_reach,'saves',p_saves,'shares',p_shares,'comments',p_comments,'likes',p_likes,'plays',p_plays))),now())
  on conflict (post_id) do update set
   metrics=jsonb_set(public.pulse_post_outcomes.metrics,'{instagram}',coalesce(public.pulse_post_outcomes.metrics->'instagram','{}'::jsonb)||excluded.metrics->'instagram',true),
   collected_at=now(),updated_at=now();
 end if;
end;
$$;

do $mig$
declare sch text:=current_setting('pulse.private_schema'); editorial_src text; editorial_url text;
begin
 execute replace($pulsefn$
create or replace function public.pulse_insights_due(p_limit integer default 5)
returns table(job_id uuid,account_id uuid,media_id text,media_type text,permalink text,ig_user_id text,token text)
language plpgsql security definer set search_path='' as $fn$
declare lim integer:=least(greatest(coalesce(p_limit,5),1),20);
begin
 if to_regclass('public.pulse_reel_jobs') is null then
  return query
  select j.id,j.account_id,j.media_id,j.media_type,j.permalink,c.ig_user_id,s.decrypted_secret
  from public.pulse_publication_jobs j
  join __SCHEMA__.pulse_meta_connections c on c.account_id=j.account_id
  join vault.decrypted_secrets s on s.id=c.token_secret_id
  where j.state='published' and j.media_id is not null and j.media_id ~ '^[0-9]{5,40}$' and c.expires_at>now()
    and (c.insights_granted or c.scopes && array['instagram_manage_insights','instagram_business_manage_insights'])
    and not exists(select 1 from public.pulse_media_insights i where i.media_id=j.media_id and i.collected_at>now()-interval '6 hours')
  order by j.published_at desc nulls last
  limit lim;
 else
  return query
  select due.job_id,due.account_id,due.media_id,due.media_type,due.permalink,due.ig_user_id,due.token
  from (
   select j.id as job_id,j.account_id,j.media_id,j.media_type,j.permalink,c.ig_user_id,s.decrypted_secret as token,j.published_at
   from public.pulse_publication_jobs j
   join __SCHEMA__.pulse_meta_connections c on c.account_id=j.account_id
   join vault.decrypted_secrets s on s.id=c.token_secret_id
   where j.state='published' and j.media_id is not null and j.media_id ~ '^[0-9]{5,40}$' and c.expires_at>now()
     and (c.insights_granted or c.scopes && array['instagram_manage_insights','instagram_business_manage_insights'])
     and not exists(select 1 from public.pulse_media_insights i where i.media_id=j.media_id and i.collected_at>now()-interval '6 hours')
   union all
   select r.id,r.account_id,r.media_id,'reel'::text,r.permalink,c.ig_user_id,s.decrypted_secret,r.published_at
   from public.pulse_reel_jobs r
   join __SCHEMA__.pulse_meta_connections c on c.account_id=r.account_id
   join vault.decrypted_secrets s on s.id=c.token_secret_id
   where r.state='published' and r.media_id is not null and r.media_id ~ '^[0-9]{5,40}$' and c.expires_at>now()
     and (c.insights_granted or c.scopes && array['instagram_manage_insights','instagram_business_manage_insights'])
     and not exists(select 1 from public.pulse_media_insights i where i.media_id=r.media_id and i.collected_at>now()-interval '6 hours')
     and not exists(select 1 from public.pulse_publication_jobs j where j.media_id=r.media_id and j.state='published')
  ) due
  order by due.published_at desc nulls last
  limit lim;
 end if;
end;
$fn$;
$pulsefn$, '__SCHEMA__', quote_ident(sch));

 execute replace($pulsefn$
create or replace function __SCHEMA__.pulse_publisher_tick() returns void
language plpgsql security definer set search_path='' as $fn$
declare base text; secret text; reel_due boolean:=false;
begin
 if to_regclass('public.pulse_reel_jobs') is not null then
  execute $q$
   select exists(
    select 1 from public.pulse_reel_jobs r
    join __SCHEMA__.pulse_meta_connections c on c.account_id=r.account_id
    where r.state='published' and r.media_id is not null and r.media_id ~ '^[0-9]{5,40}$' and c.expires_at>now()
      and (c.insights_granted or c.scopes && array['instagram_manage_insights','instagram_business_manage_insights'])
      and not exists(select 1 from public.pulse_media_insights i where i.media_id=r.media_id and i.collected_at>now()-interval '6 hours')
   )
  $q$ into reel_due;
 end if;
 if not (
   exists(select 1 from public.pulse_publication_jobs j
          where (j.state='scheduled' and j.scheduled_at<=now() and coalesce(j.next_attempt_at,'-infinity')<=now())
             or (j.state='publishing' and j.lease_until<now()))
   or exists(select 1 from __SCHEMA__.pulse_meta_connections c
             where c.expires_at>now() and c.expires_at<now()+interval '15 days' and c.refreshed_at<now()-interval '1 day')
   or exists(select 1 from public.pulse_publication_jobs j
             join __SCHEMA__.pulse_meta_connections c on c.account_id=j.account_id
             where j.state='published' and j.media_id is not null and c.expires_at>now()
               and (c.insights_granted or c.scopes && array['instagram_manage_insights','instagram_business_manage_insights'])
               and not exists(select 1 from public.pulse_media_insights i where i.media_id=j.media_id and i.collected_at>now()-interval '6 hours'))
   or reel_due
 ) then return; end if;
 select s.decrypted_secret into base from vault.decrypted_secrets s where s.name='pulse_functions_base_url';
 select s.decrypted_secret into secret from vault.decrypted_secrets s where s.name='pulse_publisher_cron_secret';
 if base is null or secret is null or base !~ '^https://[a-z0-9]+\.supabase\.co$' then return; end if;
 perform net.http_post(
  url:=base||'/functions/v1/pulse-publisher',
  headers:=jsonb_build_object('Content-Type','application/json','x-pulse-cron',secret),
  body:='{"action":"tick"}'::jsonb,
  timeout_milliseconds:=150000);
end;
$fn$;
$pulsefn$, '__SCHEMA__', quote_ident(sch));
 execute format('revoke all on function %I.pulse_publisher_tick() from public,anon,authenticated',sch);

 if to_regprocedure(sch||'.pulse_editorial_tick()') is not null then
  execute format('select pg_get_functiondef(%L::regprocedure)',sch||'.pulse_editorial_tick()') into editorial_src;
  editorial_url:=(regexp_match(editorial_src,'https://[^'']+/functions/v1/pulse-editorial'))[1];
 end if;
 if editorial_url is null then
  editorial_url:='https://YOUR_PROJECT.supabase.co/functions/v1/pulse-editorial';
 end if;
 execute format($fn$
create or replace function %I.pulse_editorial_tick() returns void
language plpgsql security definer set search_path='' as $body$
begin
 if exists(
  select 1 from public.pulse_publication_jobs j
  left join public.pulse_post_outcomes o on o.post_id=j.post_id
  where j.state='published' and j.media_id is not null and j.post_id is not null
    and (o.collected_at is null or o.collected_at<now()-interval '1 hour' or o.automation_state='failed')
 ) then
  perform net.http_post(
   url:=%L,
   headers:=jsonb_build_object('Content-Type','application/json','x-pulse-cron',(select s.decrypted_secret from vault.decrypted_secrets s where s.name='pulse_publisher_cron_secret')),
   body:='{"action":"tick"}'::jsonb,
   timeout_milliseconds:=150000);
 end if;
end;
$body$;
$fn$, sch, editorial_url);
 execute format('revoke all on function %I.pulse_editorial_tick() from public,anon,authenticated',sch);
end
$mig$;

revoke all on function public.pulse_insights_due(integer) from public,anon,authenticated;
grant execute on function public.pulse_insights_due(integer) to service_role;
revoke all on function public.pulse_insights_save(text,uuid,uuid,text,text,bigint,bigint,bigint,bigint,bigint,bigint,jsonb,text) from public,anon,authenticated;
grant execute on function public.pulse_insights_save(text,uuid,uuid,text,text,bigint,bigint,bigint,bigint,bigint,bigint,jsonb,text) to service_role;
