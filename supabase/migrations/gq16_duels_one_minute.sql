-- Multiplayer 0.8: duels of 1 minute (kind 't60').
--   * Nobody sees the opponent's score until both players have played (no live bar, no ghost).
--   * Random: the player joins the oldest random duel that is still open (so both get the same
--     blocks) or opens a new one. A random duel without an opponent expires after 24 hours.
--   * Friends: at most one open challenge between two players; both may cancel it until both
--     have played. A friend challenge also expires after 24 hours. Cancelled or expired duels
--     have no winner.
--   * duel60_mine() gives the scoreboard (played, won, lost, draw), the active duels and the history.
--   * Push: gridquake.push_tokens keeps the phone's FCM token; the Edge Function gq-push sends the
--     message (challenge, result) and marks it as sent in the duel.
-- The new functions have their own names (duel60_*) so the 3-minute duels of the apps 0.7.x keep
-- working until 0.8 is out. Unfinished old duels never show in the new screen; finished ones count
-- in the scoreboard and the history.

alter table gridquake.duels drop constraint if exists duels_kind_check;
alter table gridquake.duels add constraint duels_kind_check check (kind in ('m20', 't180', 't60'));
alter table gridquake.duels drop constraint if exists duels_status_check;
alter table gridquake.duels add constraint duels_status_check check (status in ('open', 'matched', 'cancelled', 'expired'));
alter table gridquake.duels add column if not exists cancelled_by uuid;
alter table gridquake.duels add column if not exists push_challenge_at timestamptz;
alter table gridquake.duels add column if not exists push_result_at timestamptz;
create index if not exists duels_from_idx on gridquake.duels (from_id, created_at desc);
create index if not exists duels_to_idx on gridquake.duels (to_id, created_at desc);
create index if not exists duels_open_idx on gridquake.duels (created_at) where status = 'open';

-- The state of a duel for one player:
--   play     : this player still has to play
--   waiting  : this player played, the opponent not yet (or there is no opponent yet)
--   done     : both played (scores visible)
--   cancelled, expired : no result
create or replace function gridquake.duel60_state(d gridquake.duels, v uuid) returns text
language sql stable set search_path to ''
as $$
  select case
    when d.from_score is not null and d.to_score is not null then 'done'
    when d.status = 'cancelled' then 'cancelled'
    when d.status = 'expired' or d.created_at < now() - interval '24 hours' then 'expired'
    when (case when d.from_id = v then d.from_score else d.to_score end) is null then 'play'
    else 'waiting' end
$$;

create or replace function gridquake.duel60_json(d gridquake.duels, v uuid) returns jsonb
language sql stable security definer set search_path to ''
as $$
  select jsonb_build_object('id', d.id, 'seed', d.seed, 'mode', d.mode, 'kind', d.kind,
    'state', gridquake.duel60_state(d, v), 'created_at', d.created_at,
    'expires_at', d.created_at + interval '24 hours',
    'mine', d.from_id = v,
    'opponent', (select nickname from gridquake.players where id = case when d.from_id = v then d.to_id else d.from_id end),
    'opponent_id', case when d.from_id = v then d.to_id else d.from_id end,
    'my_score', case when d.from_id = v then d.from_score else d.to_score end,
    -- the opponent's score only once both have played
    'their_score', case when d.from_score is not null and d.to_score is not null
                        then case when d.from_id = v then d.to_score else d.from_score end end,
    'cancelled_by_me', d.cancelled_by = v)
$$;

-- Random opponent: join the oldest open random duel of someone else (same seed, same blocks),
-- or open a new one. Only duels whose owner played, or is playing right now, are joined.
create or replace function gridquake.duel60_random() returns jsonb
language plpgsql security definer set search_path to ''
as $$
declare v uuid := gridquake.me(); d gridquake.duels%rowtype;
begin
  select * into d from gridquake.duels
    where status = 'open' and kind = 't60' and mode = 'random' and from_id <> v
      and created_at > now() - interval '23 hours'
      and (from_score is not null or created_at > now() - interval '3 minutes')
    order by created_at limit 1 for update skip locked;
  if d.id is not null then
    update gridquake.duels set status = 'matched', to_id = v where id = d.id returning * into d;
  else
    insert into gridquake.duels (mode, kind, from_id) values ('random', 't60', v) returning * into d;
  end if;
  return gridquake.duel60_json(d, v);
end $$;

-- Challenge a friend: at most one open challenge between two players.
create or replace function gridquake.duel60_challenge(p_friend uuid) returns jsonb
language plpgsql security definer set search_path to ''
as $$
declare v uuid := gridquake.me(); d gridquake.duels%rowtype;
begin
  if not exists (select 1 from gridquake.friendships where player_id = v and friend_id = p_friend) then
    return jsonb_build_object('status', 'not_friends'); end if;
  perform pg_advisory_xact_lock(hashtextextended(least(v, p_friend)::text || greatest(v, p_friend)::text, 0));
  select * into d from gridquake.duels
    where kind = 't60' and mode = 'friend' and status = 'matched'
      and ((from_id = v and to_id = p_friend) or (from_id = p_friend and to_id = v))
      and (from_score is null or to_score is null) and created_at > now() - interval '24 hours'
    order by created_at desc limit 1;
  if d.id is not null then
    return jsonb_build_object('status', 'pending', 'duel', gridquake.duel60_json(d, v)); end if;
  insert into gridquake.duels (mode, kind, status, from_id, to_id) values ('friend', 't60', 'matched', v, p_friend) returning * into d;
  return jsonb_build_object('status', 'ok', 'duel', gridquake.duel60_json(d, v));
end $$;

create or replace function gridquake.duel60_submit(p_duel uuid, p_score integer, p_prog integer[]) returns jsonb
language plpgsql security definer set search_path to ''
as $$
declare v uuid := gridquake.me(); d gridquake.duels%rowtype;
begin
  if p_score is null or p_score < 0 or p_score > 380000 or p_prog is null or cardinality(p_prog) > 61 then
    return jsonb_build_object('status', 'rejected'); end if;
  select * into d from gridquake.duels where id = p_duel for update;
  if d.id is null or (d.from_id <> v and d.to_id is distinct from v) then return jsonb_build_object('status', 'unknown'); end if;
  if d.kind <> 't60' then return jsonb_build_object('status', 'wrong_kind'); end if;
  if gridquake.duel60_state(d, v) in ('cancelled', 'expired') then
    return jsonb_build_object('status', 'closed', 'duel', gridquake.duel60_json(d, v)); end if;
  if d.from_id = v then
    if d.from_score is not null then return jsonb_build_object('status', 'already'); end if;
    update gridquake.duels set from_score = p_score, from_prog = p_prog, from_at = now() where id = d.id returning * into d;
  else
    if d.to_score is not null then return jsonb_build_object('status', 'already'); end if;
    update gridquake.duels set to_score = p_score, to_prog = p_prog, to_at = now() where id = d.id returning * into d;
  end if;
  return jsonb_build_object('status', 'accepted', 'duel', gridquake.duel60_json(d, v));
end $$;

-- Either player may cancel until both have played. A cancelled duel has no winner.
create or replace function gridquake.duel60_cancel(p_duel uuid) returns jsonb
language plpgsql security definer set search_path to ''
as $$
declare v uuid := gridquake.me(); d gridquake.duels%rowtype;
begin
  select * into d from gridquake.duels where id = p_duel for update;
  if d.id is null or (d.from_id <> v and d.to_id is distinct from v) then return jsonb_build_object('status', 'unknown'); end if;
  if gridquake.duel60_state(d, v) not in ('play', 'waiting') then
    return jsonb_build_object('status', 'closed', 'duel', gridquake.duel60_json(d, v)); end if;
  update gridquake.duels set status = 'cancelled', cancelled_by = v where id = d.id returning * into d;
  return jsonb_build_object('status', 'ok', 'duel', gridquake.duel60_json(d, v));
end $$;

-- Scoreboard, active duels and history in one call.
create or replace function gridquake.duel60_mine() returns jsonb
language sql stable security definer set search_path to ''
as $$
  with me as (select gridquake.me() as v),
  mine as (select d as r, gridquake.duel60_state(d, me.v) as st, me.v as v, d.kind, d.created_at,
                  case when d.from_id = me.v then d.from_score else d.to_score end as a,
                  case when d.from_id = me.v then d.to_score else d.from_score end as b
           from gridquake.duels d, me where d.from_id = me.v or d.to_id = me.v)
  select jsonb_build_object(
    'stats', (select jsonb_build_object('played', count(*), 'won', count(*) filter (where a > b),
                'lost', count(*) filter (where a < b), 'draw', count(*) filter (where a = b)) from mine where st = 'done'),
    'active', coalesce((select jsonb_agg(gridquake.duel60_json(m.r, m.v) order by m.created_at desc)
                        from mine m where m.st in ('play', 'waiting') and m.kind = 't60'), '[]'::jsonb),
    'history', coalesce((select jsonb_agg(gridquake.duel60_json(m.r, m.v) order by m.created_at desc)
                         from (select * from mine where st = 'done'
                                  or (st in ('cancelled', 'expired') and kind = 't60' and created_at > now() - interval '7 days')
                               order by created_at desc limit 50) m), '[]'::jsonb))
$$;

-- Push tokens: one row per phone, linked to the player who last used it.
create table if not exists gridquake.push_tokens (
  token text primary key,
  player_id uuid not null references gridquake.players(id) on delete cascade,
  updated_at timestamptz not null default now()
);
create index if not exists push_tokens_player_idx on gridquake.push_tokens (player_id);
alter table gridquake.push_tokens enable row level security;
revoke all on gridquake.push_tokens from public, anon, authenticated;

create or replace function gridquake.push_register(p_token text) returns jsonb
language plpgsql security definer set search_path to ''
as $$
declare v uuid := gridquake.me();
begin
  if p_token is null or length(p_token) < 20 or length(p_token) > 4096 then return jsonb_build_object('status', 'rejected'); end if;
  insert into gridquake.push_tokens (token, player_id) values (p_token, v)
    on conflict (token) do update set player_id = excluded.player_id, updated_at = now();
  return jsonb_build_object('status', 'ok');
end $$;

revoke execute on function gridquake.duel60_state(gridquake.duels, uuid), gridquake.duel60_json(gridquake.duels, uuid) from public, anon, authenticated;
revoke execute on function gridquake.duel60_random(), gridquake.duel60_challenge(uuid), gridquake.duel60_submit(uuid, integer, integer[]),
  gridquake.duel60_cancel(uuid), gridquake.duel60_mine(), gridquake.push_register(text) from public, anon;
grant execute on function gridquake.duel60_random(), gridquake.duel60_challenge(uuid), gridquake.duel60_submit(uuid, integer, integer[]),
  gridquake.duel60_cancel(uuid), gridquake.duel60_mine(), gridquake.push_register(text) to authenticated;
