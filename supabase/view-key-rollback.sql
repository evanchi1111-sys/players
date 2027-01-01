-- 恢復公開讀取（只有在 view-key-2-close.sql 執行後網站出問題時才用）
-- 執行後任何人又可以讀到選手、比分和照片；密鑰和資料都會保留。
do $$
declare
  t text;
  n text;
begin
  foreach t in array array['people', 'results', 'event_archives', 'event_media', 'teams', 'matches',
                           'sg_divisions', 'sg_players', 'sg_matches', 'tl_teams', 'tl_players', 'tl_matches'] loop
    if to_regclass('public.' || t) is null then continue; end if;
    n := case t when 'people' then 'people public read' when 'results' then 'results public read'
                when 'event_archives' then 'archives public read' when 'event_media' then 'media public read'
                when 'tl_matches' then 'public read published' else 'public read' end;
    execute format('drop policy if exists %I on public.%I', n, t);
    execute format('create policy %I on public.%I for select using (%s)', n, t, case when t = 'tl_matches' then 'published' else 'true' end);
    if t not in ('event_archives', 'event_media')
       and not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;

  update storage.buckets set public = true where id in ('people-photos', 'sg-photos', 'event-media');

  if to_regclass('public.tl_lineups') is not null then
    execute $q$
      create or replace function public.tl_public_lineups()
      returns table (match_id uuid, team_id uuid, slots jsonb)
      language sql stable security definer set search_path = public as $f$
        select l.match_id, l.team_id, l.slots
        from public.tl_lineups l
        join public.tl_matches m on m.id = l.match_id
        where m.a_locked and m.b_locked and (m.published or public.tl_is_organizer());
      $f$
    $q$;
  end if;

  update public.tt_view_key set enforced = false where id = 1;
end $$;
