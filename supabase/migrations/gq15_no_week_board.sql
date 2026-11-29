-- The weekly leaderboard is removed (0.7.3): only World and Friends remain.
-- 1. gq_leaderboard no longer accepts the scope 'week' (it raises 'unknown scope').
-- 2. The profile no longer carries week_best.
-- The scores table stays: it keeps the history and the 10-second limit per score.
-- Undo: restore gq_leaderboard and profile_json as they were before this migration
-- (scope 'week' = max score since Monday 00:00 Brussels time; 'week_best' in the profile).

create or replace function public.gq_leaderboard(p_scope text, p_limit integer default 50)
 returns jsonb
 language plpgsql
 stable security definer
 set search_path to ''
as $function$
declare v uuid := gridquake.me(); v_limit integer := least(greatest(coalesce(p_limit, 50), 1), 100);
  v_rows jsonb; v_me jsonb;
begin
  if p_scope is null or p_scope not in ('world','friends') then raise exception 'unknown scope' using errcode = '22023'; end if;
  with board as (
    select p.id, p.nickname, p.best as pts
    from gridquake.players p
    where p_scope <> 'friends' or p.id = v or p.id in (select f.friend_id from gridquake.friendships f where f.player_id = v)
  ), ranked as (select id, nickname, pts, rank() over (order by pts desc) as rank from board where pts > 0)
  select coalesce((select jsonb_agg(jsonb_build_object('rank', r.rank, 'nickname', r.nickname, 'score', r.pts, 'me', r.id = v,
             'friend', exists (select 1 from gridquake.friendships f where f.player_id = v and f.friend_id = r.id)) order by r.rank, r.nickname)
           from (select * from ranked order by rank, nickname limit v_limit) r), '[]'::jsonb),
         (select jsonb_build_object('rank', r.rank, 'nickname', r.nickname, 'score', r.pts, 'me', true) from ranked r where r.id = v)
    into v_rows, v_me;
  return jsonb_build_object('scope', p_scope, 'top', v_rows, 'me', v_me);
end $function$;

create or replace function gridquake.profile_json(p_id uuid)
 returns jsonb
 language sql
 stable security definer
 set search_path to ''
as $function$
  select jsonb_build_object('nickname', p.nickname, 'lang', p.lang, 'friend_code', p.friend_code, 'best', p.best,
    'camp', coalesce((select jsonb_object_agg(c.level::text, c.stars) from gridquake.camp_stars c where c.player_id = p.id), '{}'::jsonb),
    'medals', p.medals)
  from gridquake.players p where p.id = p_id;
$function$;
