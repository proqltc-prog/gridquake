-- Push messages for the 1-minute duels (0.8). Only the Edge Function gq-push (service role) calls these.
-- push_claim decides which message a duel needs after an action of the caller, marks it as sent
-- (so it is sent once), and returns the recipient's language, the texts' data and the phone tokens:
--   * challenge: a friend duel was made by the caller -> to the challenged friend
--   * result   : both have played -> to the other player (the caller sees the result on screen)
-- push_forget removes a token that Firebase no longer knows (app removed).

create or replace function gridquake.push_claim(p_duel uuid, p_caller uuid) returns jsonb
language plpgsql security definer set search_path to ''
as $$
declare d gridquake.duels%rowtype; msgs jsonb := '[]'::jsonb; rcpt uuid; st text;
begin
  select * into d from gridquake.duels where id = p_duel for update;
  if d.id is null or d.kind <> 't60' or (d.from_id <> p_caller and d.to_id is distinct from p_caller) then return msgs; end if;
  st := gridquake.duel60_state(d, p_caller);
  if d.mode = 'friend' and d.push_challenge_at is null and p_caller = d.from_id and st in ('play', 'waiting') then
    update gridquake.duels set push_challenge_at = now() where id = d.id;
    msgs := msgs || jsonb_build_array(jsonb_build_object('kind', 'challenge', 'to', d.to_id,
      'name', (select nickname from gridquake.players where id = d.from_id)));
  end if;
  if st = 'done' and d.push_result_at is null then
    update gridquake.duels set push_result_at = now() where id = d.id;
    rcpt := case when p_caller = d.from_id then d.to_id else d.from_id end;
    msgs := msgs || jsonb_build_array(jsonb_build_object('kind', 'result', 'to', rcpt,
      'name', (select nickname from gridquake.players where id = p_caller),
      'mine', case when rcpt = d.from_id then d.from_score else d.to_score end,
      'theirs', case when rcpt = d.from_id then d.to_score else d.from_score end));
  end if;
  return coalesce((select jsonb_agg(m || jsonb_build_object('duel', d.id,
      'lang', (select lang from gridquake.players where id = (m->>'to')::uuid),
      'tokens', coalesce((select jsonb_agg(t.token) from gridquake.push_tokens t where t.player_id = (m->>'to')::uuid), '[]'::jsonb)))
    from jsonb_array_elements(msgs) m), '[]'::jsonb);
end $$;

create or replace function gridquake.push_forget(p_token text) returns void
language sql security definer set search_path to ''
as $$ delete from gridquake.push_tokens where token = p_token $$;

revoke execute on function gridquake.push_claim(uuid, uuid), gridquake.push_forget(text) from public, anon, authenticated;
grant execute on function gridquake.push_claim(uuid, uuid), gridquake.push_forget(text) to service_role;
