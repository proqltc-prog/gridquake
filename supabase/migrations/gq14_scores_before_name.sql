-- Scores played before the player chose a username now count in the leaderboard.
--
-- Until now gq_submit_score refused every score from a player without a username
-- (gridquake.me() raises 'unknown player'), so games played before the name was
-- chosen were lost. Now:
-- 1. Scores of a player without a name go to gridquake.unnamed_scores (same checks).
-- 2. gq_register moves them into gridquake.scores when the name is chosen, and raises best.
-- 3. gridquake.import_best lets the app send a record kept only on the phone
--    (from an older app version, or a game that could not reach the server). It only
--    raises players.best, so the weekly board stays built from real games.

create table if not exists gridquake.unnamed_scores (
  id bigint generated always as identity primary key,
  player_id uuid not null references auth.users(id) on delete cascade,
  score integer not null,
  moves integer not null,
  duration_ms integer not null,
  created_at timestamptz not null default now()
);
create index if not exists unnamed_scores_player_idx on gridquake.unnamed_scores (player_id);
alter table gridquake.unnamed_scores enable row level security;
revoke all on gridquake.unnamed_scores from public, anon, authenticated;

-- Same checks as before for every score; a player without a name keeps the score aside.
create or replace function public.gq_submit_score(p_score integer, p_moves integer, p_duration_ms integer)
 returns jsonb
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare v uuid := auth.uid(); v_last timestamptz; v_new boolean;
begin
  if v is null then raise exception 'not signed in' using errcode = '28000'; end if;
  if p_score is null or p_moves is null or p_duration_ms is null or p_score < 0 or p_moves < 1
     or p_moves > 2000 or p_duration_ms < p_moves * 250 or p_duration_ms > 6 * 3600 * 1000
     or p_score > p_moves * 60000 + 50000 then
    return jsonb_build_object('status', 'rejected');
  end if;
  if not exists (select 1 from gridquake.players where id = v) then
    select max(created_at) into v_last from gridquake.unnamed_scores where player_id = v;
    if v_last is not null and now() - v_last < interval '10 seconds' then return jsonb_build_object('status', 'rejected'); end if;
    insert into gridquake.unnamed_scores (player_id, score, moves, duration_ms) values (v, p_score, p_moves, p_duration_ms);
    return jsonb_build_object('status', 'stored');
  end if;
  select max(created_at) into v_last from gridquake.scores where player_id = v;
  if v_last is not null and now() - v_last < interval '10 seconds' then return jsonb_build_object('status', 'rejected'); end if;
  insert into gridquake.scores (player_id, score, moves, duration_ms) values (v, p_score, p_moves, p_duration_ms);
  select p_score > best into v_new from gridquake.players where id = v;
  update gridquake.players set best = greatest(best, p_score), last_seen_at = now() where id = v;
  return jsonb_build_object('status', 'accepted', 'new_best', v_new, 'profile', gridquake.profile_json(v));
end $function$;

-- As before, plus: a new player takes along the scores played before choosing the name.
create or replace function public.gq_register(p_nickname text, p_lang text)
 returns jsonb
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare v uuid := auth.uid(); n text := regexp_replace(btrim(coalesce(p_nickname, '')), '\s+', ' ', 'g'); cur text;
begin
  if v is null then raise exception 'not signed in' using errcode = '28000'; end if;
  select nickname into cur from gridquake.players where id = v;
  if cur is not null and cur <> n then return jsonb_build_object('status', 'locked', 'profile', gridquake.profile_json(v)); end if;
  if cur is null then
    if not gridquake.valid_nickname(n) then return jsonb_build_object('status', 'invalid'); end if;
    if public.is_blocked_username(n) or public.is_blocked_username(translate(lower(n), '013457', 'oieast'))
       or gridquake.reserved_nickname(n) then return jsonb_build_object('status', 'blocked'); end if;
    if exists (select 1 from gridquake.players where lower(nickname) = lower(n) and id <> v) then
      return jsonb_build_object('status', 'taken'); end if;
  end if;
  begin
    insert into gridquake.players (id, nickname, lang)
      values (v, n, case when p_lang in ('nl','fr','de','en') then p_lang else 'en' end)
      on conflict (id) do update set lang = excluded.lang, last_seen_at = now();
  exception when unique_violation then
    return jsonb_build_object('status', 'taken');
  end;
  if cur is null then
    insert into gridquake.scores (player_id, score, moves, duration_ms, created_at)
      select v, score, moves, duration_ms, created_at from gridquake.unnamed_scores where player_id = v;
    update gridquake.players set best = greatest(best, coalesce((select max(score) from gridquake.unnamed_scores where player_id = v), 0))
      where id = v;
    delete from gridquake.unnamed_scores where player_id = v;
  end if;
  return jsonb_build_object('status', 'ok', 'profile', gridquake.profile_json(v));
end $function$;

-- A record kept on the phone that the server does not know yet. Same plausibility
-- checks as a submitted score; it only raises the all-time best.
create or replace function gridquake.import_best(p_score integer, p_moves integer, p_duration_ms integer)
 returns jsonb
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare v uuid := gridquake.me();
begin
  if p_score is null or p_moves is null or p_duration_ms is null or p_score < 0 or p_moves < 1
     or p_moves > 2000 or p_duration_ms < p_moves * 250 or p_duration_ms > 6 * 3600 * 1000
     or p_score > p_moves * 60000 + 50000 then
    return jsonb_build_object('status', 'rejected');
  end if;
  update gridquake.players set best = greatest(best, p_score), last_seen_at = now() where id = v;
  return jsonb_build_object('status', 'ok', 'profile', gridquake.profile_json(v));
end $function$;
revoke execute on function gridquake.import_best(integer, integer, integer) from public, anon;
grant execute on function gridquake.import_best(integer, integer, integer) to authenticated;

-- Deleting the account also removes scores played without a name
-- (the login itself stays when the player also plays Seed & Destroy).
create or replace function public.gq_delete_me()
 returns jsonb
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare v uuid := auth.uid();
begin
  if v is null then raise exception 'not signed in' using errcode = '28000'; end if;
  delete from gridquake.unnamed_scores where player_id = v;
  delete from gridquake.players where id = v;
  if not exists (select 1 from public.players where id = v) then
    delete from auth.users where id = v;
  end if;
  return jsonb_build_object('status', 'deleted');
end $function$;
