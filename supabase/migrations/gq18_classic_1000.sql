-- gq18: Classic pays 1 coin per 1000 points (was 1500), with no maximum per game or per day.
-- Kept: a score above 5,000,000 is refused, a new game pays at most once a minute, a rescued game only pays the extra part.
create or replace function gridquake.earn_classic(p_game text, p_score integer) returns jsonb language plpgsql security definer set search_path = ''
as $$
declare v uuid := auth.uid(); w gridquake.wallets%rowtype; d date := gridquake.brussels_day(); total integer; gain integer; same boolean;
  today_coins integer;
begin
  if v is null then raise exception 'not signed in' using errcode = '28000'; end if;
  if p_game is null or length(p_game) > 40 or p_score is null or p_score < 0 or p_score > 5000000 then
    return jsonb_build_object('status', 'rejected'); end if;
  perform gridquake.ensure_wallet(v);
  select * into w from gridquake.wallets where player_id = v for update;
  same := w.classic_game = p_game;
  -- a new game pays at most once a minute (a real game takes longer)
  if not same and w.classic_at is not null and w.classic_at > now() - interval '1 minute' then
    return jsonb_build_object('status', 'limit', 'gain', 0, 'wallet', gridquake.wallet_json(v));
  end if;
  total := p_score / 1000;
  gain := greatest(0, total - case when same then w.classic_paid else 0 end);
  today_coins := case when w.classic_day = d then w.classic_coins else 0 end;
  update gridquake.wallets set coins = coins + gain, classic_game = p_game,
    classic_paid = case when same then greatest(w.classic_paid, total) else total end,
    classic_at = case when same then w.classic_at else now() end,
    classic_coins = today_coins + gain, classic_day = d, updated_at = now()
    where player_id = v;
  return jsonb_build_object('status', 'ok', 'gain', gain, 'wallet', gridquake.wallet_json(v));
end $$;
