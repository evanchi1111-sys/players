-- 專屬連結 1／2：新增密鑰（只新增，不關閉任何東西）
-- 單打賽、雙打賽、團體賽、選手資料庫、英雄榜共用同一把密鑰。
-- 到 Supabase → SQL Editor → New query → 貼上整份 → Run。可以重複執行，密鑰不會變。
-- 執行後舊網頁照常可用；等新版網站上線、同事都拿到新連結，再執行 view-key-2-close.sql。

-- ---------- 1. 密鑰（只有一筆，網頁讀不到） ----------
create table if not exists public.tt_view_key (
  id         int primary key default 1 check (id = 1),
  key        text not null,
  enforced   boolean not null default false,  -- true = 已關閉公開讀取，沒有密鑰就看不到
  updated_at timestamptz not null default now()
);
alter table public.tt_view_key enable row level security;  -- 不設規則 = 網頁完全無法存取
revoke all on public.tt_view_key from anon, authenticated;

create or replace function public.tt__new_key() returns text
language sql volatile set search_path = public as $$
  select translate(encode(extensions.gen_random_bytes(18), 'base64'), '+/=', '-_')
$$;
insert into public.tt_view_key (id, key) values (1, public.tt__new_key()) on conflict (id) do nothing;

-- ---------- 2. 判斷能不能看 ----------
-- 網頁每次讀取都會在 x-view-key 標頭帶上密鑰
create or replace function public.tt__key_ok() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.tt_view_key
    where key = nullif(current_setting('request.headers', true), '')::json ->> 'x-view-key'
  )
$$;

create or replace function public.tt_can_view() returns boolean
language sql stable security definer set search_path = public as $$
  select public.tt__key_ok() or public.people_is_organizer()
$$;

-- 網頁開啟時詢問狀態。topic 是即時通知的頻道，由密鑰算出來，沒有密鑰猜不到；key 只給主辦（分享連結用）
create or replace function public.tt_access() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  k   public.tt_view_key%rowtype;
  org boolean := public.people_is_organizer();
begin
  select * into k from public.tt_view_key where id = 1;
  if org or public.tt__key_ok() then
    return jsonb_build_object('ok', true, 'enforced', k.enforced, 'organizer', org,
      'topic', 'tt-' || left(encode(extensions.digest(k.key, 'sha256'), 'hex'), 32),
      'key', case when org then k.key end);
  end if;
  return jsonb_build_object('ok', false, 'enforced', k.enforced, 'organizer', false);
end $$;

-- 更換密鑰：舊連結立刻失效（只有主辦）
create or replace function public.tt_key_rotate() returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v text := public.tt__new_key();
begin
  if not public.people_is_organizer() then
    return jsonb_build_object('ok', false, 'error', '沒有主辦權限，請重新登入');
  end if;
  update public.tt_view_key set key = v, updated_at = now() where id = 1;
  return jsonb_build_object('ok', true, 'key', v);
end $$;

revoke execute on function public.tt__new_key() from public, anon, authenticated;
revoke execute on function public.tt__key_ok() from public, anon, authenticated;
grant execute on function public.tt_can_view() to anon, authenticated;
grant execute on function public.tt_access() to anon, authenticated;
revoke execute on function public.tt_key_rotate() from public, anon;
grant execute on function public.tt_key_rotate() to authenticated;

-- ---------- 3. 有密鑰就能讀的規則 ----------
do $$
declare
  t text;
begin
  foreach t in array array['people', 'results', 'event_archives', 'event_media', 'teams', 'matches',
                           'sg_divisions', 'sg_players', 'sg_matches', 'tl_teams', 'tl_players', 'tl_matches'] loop
    if to_regclass('public.' || t) is null then continue; end if;
    execute format('drop policy if exists "tt view" on public.%I', t);
    execute format('create policy "tt view" on public.%I for select to anon, authenticated using (%s(select public.tt_can_view()))',
      t, case when t = 'tl_matches' then 'published and ' else '' end);  -- 團體賽未公布的場次一樣看不到
  end loop;
end $$;

-- 照片：有密鑰才能換取臨時網址
drop policy if exists "tt view photos" on storage.objects;
create policy "tt view photos" on storage.objects for select to anon, authenticated
  using (bucket_id in ('people-photos', 'sg-photos', 'event-media') and (select public.tt_can_view()));

-- ---------- 4. 關閉公開讀取（這裡只建立函式，由 view-key-2-close.sql 執行） ----------
-- 各系統的 setup.sql、people.sql 等檔案重複執行時會重建公開規則，所以它們的結尾也會呼叫這個函式再關一次。
create or replace function public.tt__close_public() returns void
language plpgsql set search_path = public as $fn$
declare
  t   text;
  p   record;
  bad text;
  tables text[] := array['people', 'results', 'event_archives', 'event_media', 'teams', 'matches',
                         'sg_divisions', 'sg_players', 'sg_matches', 'tl_teams', 'tl_players', 'tl_matches'];
begin
  foreach t in array tables loop
    if to_regclass('public.' || t) is null then continue; end if;
    if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = t and policyname = 'tt view') then
      raise exception '% 還沒有密鑰規則，請先執行 view-key-1-add.sql', t;
    end if;
    execute format('alter table public.%I enable row level security', t);
    for p in select policyname from pg_policies
             where schemaname = 'public' and tablename = t and cmd = 'SELECT' and policyname <> 'tt view' loop
      execute format('drop policy %I on public.%I', p.policyname, t);
    end loop;
    -- 即時同步改用不含內容的通知
    if exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t) then
      execute format('alter publication supabase_realtime drop table public.%I', t);
    end if;
  end loop;

  -- 除了密鑰規則，不應該還有其他開放給外人的規則；有的話整個取消
  select string_agg(tablename || '：' || policyname, '、') into bad from pg_policies
  where schemaname = 'public' and tablename = any (tables) and policyname <> 'tt view'
    and roles && array['public', 'anon']::name[];
  if bad is not null then raise exception '還有開放給外人的規則：%', bad; end if;

  update storage.buckets set public = false where id in ('people-photos', 'sg-photos', 'event-media');
  drop policy if exists "people photos public read" on storage.objects;
  drop policy if exists "sg photos public read" on storage.objects;
  drop policy if exists "event media public read" on storage.objects;

  if to_regclass('public.tl_lineups') is not null then
    execute $q$
      create or replace function public.tl_public_lineups()
      returns table (match_id uuid, team_id uuid, slots jsonb)
      language sql stable security definer set search_path = public as $f$
        select l.match_id, l.team_id, l.slots
        from public.tl_lineups l
        join public.tl_matches m on m.id = l.match_id
        where m.a_locked and m.b_locked and (m.published or public.tl_is_organizer())
          and (select public.tt_can_view());
      $f$
    $q$;
  end if;

  update public.tt_view_key set enforced = true where id = 1;
end $fn$;
revoke execute on function public.tt__close_public() from public, anon, authenticated;
