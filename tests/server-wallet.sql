-- Server tests for the wallet (gq09) and the fixed username (gq10).
-- Run in the Supabase SQL editor (project seed-and-destroy). Everything runs in one block that ends with
-- an error on purpose: the error message holds the result and the whole block is rolled back, so the
-- temporary test account and its data never stay in the database.
-- Expected: "SERVERTEST ok=37 fout=0", "NAAMTEST ok=30 fout=0", "LIMIETTEST ok=16 fout=0", "DUELTEST ok=12 fout=0", "SCORETEST ok=13 fout=0", "DUEL60TEST ok=17 fout=0" and "PUSHTEST ok=6 fout=0".
-- Note: the setting unverified_ads of gq09 became unverified_until in gq11 (an end date); SERVERTEST sets it for its own run.

do $$
declare t uuid := gen_random_uuid(); r jsonb; o text := ''; ok int := 0; bad int := 0; c0 int;
begin
  insert into auth.users(id, instance_id, aud, role, is_anonymous, created_at, updated_at) values (t,'00000000-0000-0000-0000-000000000000','authenticated','authenticated',true,now(),now());
  perform set_config('request.jwt.claims', json_build_object('sub', t, 'role','authenticated')::text, true);
  update gridquake.settings set value = to_jsonb(now() + interval '1 day') where key = 'unverified_until';
  r := gridquake.wallet(); if (r->>'coins')::int=100 and (r->'items'->>'hamer')::int=1 and (r->>'wheel_free')::bool then ok:=ok+1; else bad:=bad+1; o:=o||' S1'; end if;
  r := gridquake.buy('zetten'); if r->>'status'='ok' and (r->'wallet'->>'coins')::int=10 then ok:=ok+1; else bad:=bad+1; o:=o||' S2a'; end if;
  r := gridquake.buy('hamer'); if r->>'status'='poor' and (r->'wallet'->>'coins')::int=10 then ok:=ok+1; else bad:=bad+1; o:=o||' S2b'; end if;
  r := gridquake.buy('goud'); if r->>'status'='unknown' then ok:=ok+1; else bad:=bad+1; o:=o||' S3'; end if;
  r := gridquake.use_item('raket'); if r->>'status'='none' then ok:=ok+1; else bad:=bad+1; o:=o||' S4a'; end if;
  r := gridquake.use_item('hamer'); if r->>'status'='used' and (r->'wallet'->'items'->>'hamer')::int=0 then ok:=ok+1; else bad:=bad+1; o:=o||' S4b'; end if;
  r := gridquake.use_item('hamer'); if r->>'status'='none' then ok:=ok+1; else bad:=bad+1; o:=o||' S4c'; end if;
  r := gridquake.ad_claim('spin'); if r->>'status'='not_needed' then ok:=ok+1; else bad:=bad+1; o:=o||' S5'; end if;
  r := gridquake.wheel_spin(); if r->>'status'='ok' and (r->>'seg')::int between 0 and 9 then ok:=ok+1; else bad:=bad+1; o:=o||' S6a'; end if;
  r := gridquake.wheel_spin(); if r->>'status'='cooldown' then ok:=ok+1; else bad:=bad+1; o:=o||' S6b'; end if;
  r := gridquake.ad_claim('spin'); if r->>'status'='granted' and (r->'wallet'->>'extra')::int=1 then ok:=ok+1; else bad:=bad+1; o:=o||' S7a'; end if;
  r := gridquake.ad_claim('spin'); if r->>'status'='limit' then ok:=ok+1; else bad:=bad+1; o:=o||' S7b'; end if;
  r := gridquake.wheel_spin(); if r->>'status'='ok' then ok:=ok+1; else bad:=bad+1; o:=o||' S7c'; end if;
  r := gridquake.wheel_spin(); if r->>'status'='cooldown' then ok:=ok+1; else bad:=bad+1; o:=o||' S7d'; end if;
  r := gridquake.wallet(); c0 := (r->>'coins')::int;
  r := gridquake.ad_claim('coins'); if r->>'status'='granted' and (r->'wallet'->>'coins')::int=c0+100 and (r->'wallet'->>'ad_wait')::int between 1790 and 1800 then ok:=ok+1; else bad:=bad+1; o:=o||' S8a'; end if;
  r := gridquake.ad_claim('coins'); if r->>'status'='cooldown' then ok:=ok+1; else bad:=bad+1; o:=o||' S8b'; end if;
  update gridquake.wallets set last_ad_at = now() - interval '31 minutes' where player_id = t;
  r := gridquake.ad_claim('coins'); if r->>'status'='granted' then ok:=ok+1; else bad:=bad+1; o:=o||' S9'; end if;
  update gridquake.wallets set ad_views = 10, last_ad_at = now() - interval '2 hours' where player_id = t;
  r := gridquake.ad_claim('coins'); if r->>'status'='limit' then ok:=ok+1; else bad:=bad+1; o:=o||' S10'; end if;
  update gridquake.wallets set wheel_day = wheel_day - 1, extra_day = extra_day - 1, ad_day = ad_day - 1 where player_id = t;
  r := gridquake.wallet(); if (r->>'wheel_free')::bool and (r->>'extra_possible')::bool and (r->>'ads_left')::int=10 and (r->>'reset_in')::int between 1 and 90000 then ok:=ok+1; else bad:=bad+1; o:=o||' S11'; end if;
  r := gridquake.earn_level(5, 2); if (r->>'gain')::int=20 then ok:=ok+1; else bad:=bad+1; o:=o||' S12a'; end if;
  update gridquake.wallets set level_at = now() - interval '21 seconds' where player_id = t;
  r := gridquake.earn_level(5, 3); if (r->>'gain')::int=5 then ok:=ok+1; else bad:=bad+1; o:=o||' S12b'; end if;
  r := gridquake.earn_level(5, 3); if (r->>'gain')::int=3 then ok:=ok+1; else bad:=bad+1; o:=o||' S12c'; end if;
  r := gridquake.earn_level(5, 1); if (r->>'gain')::int=0 then ok:=ok+1; else bad:=bad+1; o:=o||' S12d'; end if;
  update gridquake.wallets set level_at = now() - interval '21 seconds' where player_id = t;
  r := gridquake.earn_level(3, 1); if jsonb_typeof(r->'chest')='object' then ok:=ok+1; else bad:=bad+1; o:=o||' S13a'; end if;
  update gridquake.wallets set last_replay_at = null where player_id = t;
  r := gridquake.earn_level(3, 1); if jsonb_typeof(r->'chest')='null' then ok:=ok+1; else bad:=bad+1; o:=o||' S13b'; end if;
  r := gridquake.earn_level(221, 3); if r->>'status'='rejected' then ok:=ok+1; else bad:=bad+1; o:=o||' S14a'; end if;
  r := gridquake.earn_level(10, 4); if r->>'status'='rejected' then ok:=ok+1; else bad:=bad+1; o:=o||' S14b'; end if;
  update gridquake.wallets set classic_at = null where player_id = t;
  r := gridquake.earn_classic('g1', 20000); if (r->>'gain')::int=20 then ok:=ok+1; else bad:=bad+1; o:=o||' S15a'; end if;
  r := gridquake.earn_classic('g1', 30000); if (r->>'gain')::int=10 then ok:=ok+1; else bad:=bad+1; o:=o||' S15b'; end if;
  r := gridquake.earn_classic('g1', 90000); if (r->>'gain')::int=60 then ok:=ok+1; else bad:=bad+1; o:=o||' S15c'; end if;
  r := gridquake.earn_classic('g2', -5); if r->>'status'='rejected' then ok:=ok+1; else bad:=bad+1; o:=o||' S15d'; end if;
  update gridquake.wallets set last_ad_at = null, ad_views = 0 where player_id = t;
  r := gridquake.record_ssv('tx-test-1', t, 'coins'); if r->>'status'='granted' then ok:=ok+1; else bad:=bad+1; o:=o||' S16a'; end if;
  r := gridquake.record_ssv('tx-test-1', t, 'coins'); if r->>'status'='duplicate' then ok:=ok+1; else bad:=bad+1; o:=o||' S16b'; end if;
  r := gridquake.record_ssv('tx-test-2', gen_random_uuid(), 'coins'); if r->>'status'='unknown' then ok:=ok+1; else bad:=bad+1; o:=o||' S16c'; end if;
  r := gridquake.record_ssv('tx-test-3', t, 'goud'); if r->>'status'='ignored' then ok:=ok+1; else bad:=bad+1; o:=o||' S16d'; end if;
  if not has_function_privilege('authenticated','gridquake.record_ssv(text,uuid,text)','execute') and not has_function_privilege('authenticated','gridquake.grant_ad(uuid,text)','execute')
     and not has_function_privilege('anon','gridquake.wallet()','execute') and has_function_privilege('authenticated','gridquake.wallet()','execute')
     and not has_function_privilege('authenticated','gridquake.profile_json(uuid)','execute') and not has_table_privilege('authenticated','gridquake.wallets','select') then ok:=ok+1; else bad:=bad+1; o:=o||' S17'; end if;
  begin update gridquake.wallets set coins = -1 where player_id = t; bad:=bad+1; o:=o||' S18'; exception when check_violation then ok:=ok+1; end;
  raise exception 'SERVERTEST ok=% fout=% %', ok, bad, o;
end $$;

do $$
declare t uuid := gen_random_uuid(); r jsonb; o text := ''; ok int := 0; bad int := 0; x text;
begin
  foreach x in array array['Blokbaas','Zoë_99','Jean-Luc','Ab1','Mia Rose','DROP TABLE'] loop
    if gridquake.valid_nickname(x) then ok:=ok+1; else bad:=bad+1; o:=o||' valid?'||x; end if; end loop;
  foreach x in array array['ab','Dit is veel te lang 123','<script>','a__b','_abc','abc-','Ana  Bo','12345','Аdmin','name'||chr(8203)||'x','x;drop','😀abc','a b c d e f g h i'] loop
    if not gridquake.valid_nickname(x) then ok:=ok+1; else bad:=bad+1; o:=o||' invalid?'||x; end if; end loop;
  foreach x in array array['Admin','4dm1n','Grid_Quake','modERator77','Pr0qltc'] loop
    if gridquake.reserved_nickname(x) then ok:=ok+1; else bad:=bad+1; o:=o||' reserved?'||x; end if; end loop;
  insert into auth.users(id, instance_id, aud, role, is_anonymous, created_at, updated_at) values (t,'00000000-0000-0000-0000-000000000000','authenticated','authenticated',true,now(),now());
  perform set_config('request.jwt.claims', json_build_object('sub', t, 'role','authenticated')::text, true);
  r := public.gq_register('<b>hi</b>','nl'); if r->>'status'='invalid' then ok:=ok+1; else bad:=bad+1; o:=o||' R1'; end if;
  r := public.gq_register('4dm1n','nl'); if r->>'status'='blocked' then ok:=ok+1; else bad:=bad+1; o:=o||' R2'; end if;
  r := public.gq_register('Testnaam Qz','nl'); if r->>'status'='ok' then ok:=ok+1; else bad:=bad+1; o:=o||' R3'; end if;
  r := public.gq_register('Andere Naam','nl'); if r->>'status'='locked' and r->'profile'->>'nickname'='Testnaam Qz' then ok:=ok+1; else bad:=bad+1; o:=o||' R4'; end if;
  r := public.gq_register('Testnaam Qz','fr'); if r->>'status'='ok' then ok:=ok+1; else bad:=bad+1; o:=o||' R5'; end if;
  if (select nickname from gridquake.players where id=t)='Testnaam Qz' then ok:=ok+1; else bad:=bad+1; o:=o||' R6'; end if;
  raise exception 'NAAMTEST ok=% fout=% %', ok, bad, o;
end $$;

-- gq11: limits against scripted coin claims, and the end date of unverified videos
do $$
declare t uuid := gen_random_uuid(); r jsonb; o text := ''; ok int := 0; bad int := 0; i int; c0 int;
begin
  insert into auth.users(id, instance_id, aud, role, is_anonymous, created_at, updated_at) values (t,'00000000-0000-0000-0000-000000000000','authenticated','authenticated',true,now(),now());
  perform set_config('request.jwt.claims', json_build_object('sub', t, 'role','authenticated')::text, true);
  update gridquake.settings set value = to_jsonb(now() + interval '1 day') where key = 'unverified_until';
  r := gridquake.earn_level(1, 2); if (r->>'gain')::int=20 then ok:=ok+1; else bad:=bad+1; o:=o||' L1a'; end if;
  r := gridquake.earn_level(2, 3); if r->>'status'='limit' and (r->>'gain')::int=0 then ok:=ok+1; else bad:=bad+1; o:=o||' L1b'; end if;
  update gridquake.wallets set level_at = now() - interval '21 seconds' where player_id = t;
  r := gridquake.earn_level(2, 3); if (r->>'gain')::int=25 then ok:=ok+1; else bad:=bad+1; o:=o||' L1c'; end if;
  update gridquake.wallets set level_at = now() - interval '21 seconds' where player_id = t;
  r := gridquake.earn_level(1, 3); if (r->>'gain')::int=5 then ok:=ok+1; else bad:=bad+1; o:=o||' L2'; end if;
  update gridquake.wallets set level_claims = 40, level_day = gridquake.brussels_day(), level_at = now() - interval '1 hour' where player_id = t;
  r := gridquake.earn_level(10, 3); if r->>'status'='limit' then ok:=ok+1; else bad:=bad+1; o:=o||' L3'; end if;
  r := gridquake.earn_level(3, 1); if jsonb_typeof(r->'chest')='null' and not ((select chests from gridquake.wallets where player_id=t) ? '3') then ok:=ok+1; else bad:=bad+1; o:=o||' L4a'; end if;
  update gridquake.wallets set level_claims = 0, level_at = now() - interval '1 hour' where player_id = t;
  r := gridquake.earn_level(3, 1); if jsonb_typeof(r->'chest')='object' then ok:=ok+1; else bad:=bad+1; o:=o||' L4b'; end if;
  update gridquake.wallets set level_at = now() - interval '1 hour', earned = '{}' where player_id = t;
  c0 := (select coins from gridquake.wallets where player_id=t);
  for i in 100..219 loop perform gridquake.earn_level(i, 3); end loop;
  if (select coins from gridquake.wallets where player_id=t) - c0 = 25 then ok:=ok+1; else bad:=bad+1; o:=o||' L5'; end if;
  r := gridquake.earn_classic('g1', 45000); if (r->>'gain')::int=45 then ok:=ok+1; else bad:=bad+1; o:=o||' C1a'; end if;
  r := gridquake.earn_classic('g2', 45000); if r->>'status'='limit' and (r->>'gain')::int=0 then ok:=ok+1; else bad:=bad+1; o:=o||' C1b'; end if;
  r := gridquake.earn_classic('g1', 45000); if (r->>'gain')::int=0 and r->>'status'='ok' then ok:=ok+1; else bad:=bad+1; o:=o||' C2'; end if;
  update gridquake.wallets set classic_at = now() - interval '2 minutes' where player_id = t;
  c0 := (select coins from gridquake.wallets where player_id=t);
  for i in 1..100 loop perform gridquake.earn_classic('x'||i, 45000); end loop;
  if (select coins from gridquake.wallets where player_id=t) - c0 = 45 then ok:=ok+1; else bad:=bad+1; o:=o||' C3'; end if;
  update gridquake.wallets set classic_coins = 290, classic_day = gridquake.brussels_day(), classic_at = now() - interval '2 minutes' where player_id = t;
  r := gridquake.earn_classic('g9', 45000); if (r->>'gain')::int=45 then ok:=ok+1; else bad:=bad+1; o:=o||' C4'; end if;
  r := gridquake.ad_claim('coins'); if r->>'status'='granted' then ok:=ok+1; else bad:=bad+1; o:=o||' A1a'; end if;
  update gridquake.settings set value = to_jsonb(now() - interval '1 second') where key = 'unverified_until';
  update gridquake.wallets set last_ad_at = null where player_id = t;
  r := gridquake.ad_claim('coins'); if r->>'status'='ssv' then ok:=ok+1; else bad:=bad+1; o:=o||' A1b'; end if;
  update gridquake.settings set value = 'null' where key = 'unverified_until';
  r := gridquake.ad_claim('coins'); if r->>'status'='ssv' then ok:=ok+1; else bad:=bad+1; o:=o||' A1c'; end if;
  raise exception 'LIMIETTEST ok=% fout=% %', ok, bad, o;
end $$;

-- Duel of 3 minutes (gq13): kind 't180', never mixed with the 20-move duels of older app versions.
-- Expected: "DUELTEST ok=12 fout=0".
do $$
declare a uuid := gen_random_uuid(); b uuid := gen_random_uuid(); r jsonb; d uuid; o text := ''; ok int := 0; bad int := 0;
  prog int[] := array(select g*100 from generate_series(0,180) g);
begin
  insert into auth.users(id, instance_id, aud, role, is_anonymous, created_at, updated_at) values
    (a,'00000000-0000-0000-0000-000000000000','authenticated','authenticated',true,now(),now()),
    (b,'00000000-0000-0000-0000-000000000000','authenticated','authenticated',true,now(),now());
  insert into gridquake.players(id, nickname) values (a,'Duel Test A'),(b,'Duel Test B');
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role','authenticated')::text, true);
  r := gridquake.duel_random(); d := (r->>'id')::uuid;
  if r->>'kind'='t180' and r->>'status'='open' then ok:=ok+1; else bad:=bad+1; o:=o||' D1'; end if;
  r := gridquake.duel_submit(d, 999999, prog); if r->>'status'='rejected' then ok:=ok+1; else bad:=bad+1; o:=o||' D2'; end if;
  r := gridquake.duel_submit(d, 5000, prog||array[1]); if r->>'status'='rejected' then ok:=ok+1; else bad:=bad+1; o:=o||' D3'; end if;
  r := public.gq_duel_submit(d, 5000, array[1,2]); if r->>'status'='wrong_kind' then ok:=ok+1; else bad:=bad+1; o:=o||' D4'; end if;
  r := gridquake.duel_submit(d, 18000, prog); if r->>'status'='accepted' then ok:=ok+1; else bad:=bad+1; o:=o||' D5'; end if;
  r := gridquake.duel_submit(d, 19000, prog); if r->>'status'='already' then ok:=ok+1; else bad:=bad+1; o:=o||' D6'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', b, 'role','authenticated')::text, true);
  r := public.gq_duel_random(); if r->>'kind'='m20' and (r->>'id')::uuid<>d then ok:=ok+1; else bad:=bad+1; o:=o||' D7'; end if;
  r := gridquake.duel_random(); if (r->>'id')::uuid=d and r->>'status'='matched' and cardinality(array(select jsonb_array_elements(r->'their_prog')))=181 then ok:=ok+1; else bad:=bad+1; o:=o||' D8'; end if;
  r := gridquake.duel_submit(d, 21000, prog); if r->>'status'='accepted' and (r->'duel'->>'their_score')::int=18000 then ok:=ok+1; else bad:=bad+1; o:=o||' D9'; end if;
  r := gridquake.duel_challenge(a); if r->>'status'='not_friends' then ok:=ok+1; else bad:=bad+1; o:=o||' D10'; end if;
  insert into gridquake.friendships(player_id, friend_id) values (b,a);
  r := gridquake.duel_challenge(a); if r->>'kind'='t180' and r->>'status'='matched' then ok:=ok+1; else bad:=bad+1; o:=o||' D11'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role','authenticated')::text, true);
  r := public.gq_duel_submit((r->>'id')::uuid, 100, array[100]); if r->>'status'='wrong_kind' then ok:=ok+1; else bad:=bad+1; o:=o||' D12'; end if;
  raise exception 'DUELTEST ok=% fout=% %', ok, bad, o;
end $$;

-- Scores before the username (gq14): kept aside, moved along when the name is chosen, record from the phone.
-- No weekly leaderboard any more (gq15): scope 'week' is refused and the profile has no week_best.
-- Expected: "SCORETEST ok=13 fout=0".
do $$
declare t uuid := gen_random_uuid(); r jsonb; o text := ''; ok int := 0; bad int := 0; nm text := 'Proef' || substr(md5(random()::text),1,8);
begin
  insert into auth.users(id, instance_id, aud, role, is_anonymous, created_at, updated_at) values (t,'00000000-0000-0000-0000-000000000000','authenticated','authenticated',true,now(),now());
  perform set_config('request.jwt.claims', json_build_object('sub', t, 'role','authenticated')::text, true);
  r := public.gq_submit_score(4000, 20, 60000); if r->>'status'='stored' then ok:=ok+1; else bad:=bad+1; o:=o||' C1'; end if;
  r := public.gq_submit_score(5000, 20, 60000); if r->>'status'='rejected' then ok:=ok+1; else bad:=bad+1; o:=o||' C2'; end if;
  r := public.gq_submit_score(999999999, 1, 60000); if r->>'status'='rejected' then ok:=ok+1; else bad:=bad+1; o:=o||' C3'; end if;
  update gridquake.unnamed_scores set created_at = now() - interval '8 days' where player_id = t;
  r := public.gq_submit_score(2500, 20, 60000); if r->>'status'='stored' then ok:=ok+1; else bad:=bad+1; o:=o||' C4'; end if;
  if (select count(*) from gridquake.unnamed_scores where player_id = t) = 2 then ok:=ok+1; else bad:=bad+1; o:=o||' C5'; end if;
  r := public.gq_register(nm, 'nl'); if r->>'status'='ok' and (r->'profile'->>'best')::int=4000 and not (r->'profile' ? 'week_best') then ok:=ok+1; else bad:=bad+1; o:=o||' C6'; end if;
  if not exists (select 1 from gridquake.unnamed_scores where player_id = t) and (select count(*) from gridquake.scores where player_id = t) = 2 then ok:=ok+1; else bad:=bad+1; o:=o||' C7'; end if;
  r := public.gq_leaderboard('world', 100); if (r->'me'->>'score')::int=4000 then ok:=ok+1; else bad:=bad+1; o:=o||' C8'; end if;
  r := gridquake.import_best(9000, 50, 30000); if r->>'status'='ok' and (r->'profile'->>'best')::int=9000 then ok:=ok+1; else bad:=bad+1; o:=o||' C9'; end if;
  r := gridquake.import_best(5000, 50, 30000); if (r->'profile'->>'best')::int=9000 then ok:=ok+1; else bad:=bad+1; o:=o||' C10'; end if;
  r := gridquake.import_best(9999999, 1, 30000); if r->>'status'='rejected' then ok:=ok+1; else bad:=bad+1; o:=o||' C11'; end if;
  update gridquake.scores set created_at = now() - interval '1 minute' where player_id = t and created_at > now() - interval '1 hour';
  r := public.gq_submit_score(3000, 20, 60000); if r->>'status'='accepted' and (r->'profile'->>'best')::int=9000 then ok:=ok+1; else bad:=bad+1; o:=o||' C12'; end if;
  begin r := public.gq_leaderboard('week', 10); bad:=bad+1; o:=o||' C13'; exception when sqlstate '22023' then ok:=ok+1; end;
  raise exception 'SCORETEST ok=% fout=% %', ok, bad, o;
end $$;

-- One-minute duels (gq16): hidden scores, random pairing with the same blocks, one open friend challenge,
-- cancel and expiry without a winner, scoreboard and history, push tokens.
-- Expected: "DUEL60TEST ok=17 fout=0".
do $$
declare a uuid := gen_random_uuid(); b uuid := gen_random_uuid(); c uuid := gen_random_uuid();
  r jsonb; x jsonb; o text := ''; ok int := 0; bad int := 0; d1 uuid; d2 uuid; d3 uuid; s1 int;
  ja jsonb := json_build_object('sub', a, 'role','authenticated'); jb jsonb := json_build_object('sub', b, 'role','authenticated');
  jc jsonb := json_build_object('sub', c, 'role','authenticated');
begin
  insert into auth.users(id, instance_id, aud, role, is_anonymous, created_at, updated_at) values
    (a,'00000000-0000-0000-0000-000000000000','authenticated','authenticated',true,now(),now()),
    (b,'00000000-0000-0000-0000-000000000000','authenticated','authenticated',true,now(),now()),
    (c,'00000000-0000-0000-0000-000000000000','authenticated','authenticated',true,now(),now());
  perform set_config('request.jwt.claims', jb::text, true); perform public.gq_register('Dub' || substr(md5(random()::text),1,8), 'nl');
  perform set_config('request.jwt.claims', jc::text, true); perform public.gq_register('Duc' || substr(md5(random()::text),1,8), 'nl');
  perform set_config('request.jwt.claims', ja::text, true); perform public.gq_register('Dua' || substr(md5(random()::text),1,8), 'nl');
  insert into gridquake.friendships (player_id, friend_id) values (a, b), (b, a);
  -- other open random duels must not get in the way of this test
  update gridquake.duels set created_at = created_at - interval '2 days' where status = 'open' and kind = 't60';

  r := gridquake.duel60_random(); d1 := (r->>'id')::uuid; s1 := (r->>'seed')::int;
  if r->>'state'='play' and r->>'kind'='t60' and r->>'opponent_id' is null then ok:=ok+1; else bad:=bad+1; o:=o||' E1'; end if;
  r := gridquake.duel60_submit(d1, 5000, array[0,100,5000]);
  if r->>'status'='accepted' and r->'duel'->>'state'='waiting' and r->'duel'->>'their_score' is null then ok:=ok+1; else bad:=bad+1; o:=o||' E2'; end if;

  perform set_config('request.jwt.claims', jb::text, true);
  r := gridquake.duel60_random();
  if (r->>'id')::uuid = d1 and (r->>'seed')::int = s1 and r->>'state'='play' then ok:=ok+1; else bad:=bad+1; o:=o||' E3'; end if;
  x := gridquake.duel60_mine();
  if exists (select 1 from jsonb_array_elements(x->'active') e where (e->>'id')::uuid = d1 and e->>'their_score' is null and e->>'my_score' is null)
    then ok:=ok+1; else bad:=bad+1; o:=o||' E4'; end if;
  r := gridquake.duel60_submit(d1, 7000, array[0,7000]);
  if r->'duel'->>'state'='done' and (r->'duel'->>'their_score')::int=5000 then ok:=ok+1; else bad:=bad+1; o:=o||' E5'; end if;

  perform set_config('request.jwt.claims', ja::text, true);
  x := gridquake.duel60_mine();
  if (x->'stats'->>'played')::int=1 and (x->'stats'->>'lost')::int=1 and (x->'history'->0->>'their_score')::int=7000
    then ok:=ok+1; else bad:=bad+1; o:=o||' E6'; end if;

  r := gridquake.duel60_challenge(b); d2 := (r->'duel'->>'id')::uuid;
  if r->>'status'='ok' and r->'duel'->>'state'='play' then ok:=ok+1; else bad:=bad+1; o:=o||' E7'; end if;
  perform set_config('request.jwt.claims', jb::text, true);
  r := gridquake.duel60_challenge(a);
  if r->>'status'='pending' and (r->'duel'->>'id')::uuid = d2 then ok:=ok+1; else bad:=bad+1; o:=o||' E8'; end if;

  perform set_config('request.jwt.claims', ja::text, true);
  perform gridquake.duel60_submit(d2, 9000, array[0,9000]);
  perform set_config('request.jwt.claims', jb::text, true);
  r := gridquake.duel60_cancel(d2);
  if r->>'status'='ok' and r->'duel'->>'state'='cancelled' and r->'duel'->>'their_score' is null then ok:=ok+1; else bad:=bad+1; o:=o||' E9'; end if;
  r := gridquake.duel60_submit(d2, 9999, array[0,9999]);
  if r->>'status'='closed' then ok:=ok+1; else bad:=bad+1; o:=o||' E10'; end if;

  perform set_config('request.jwt.claims', ja::text, true);
  x := gridquake.duel60_mine();
  if (x->'stats'->>'played')::int=1 and exists (select 1 from jsonb_array_elements(x->'history') e where (e->>'id')::uuid = d2 and e->>'state'='cancelled')
    then ok:=ok+1; else bad:=bad+1; o:=o||' E11'; end if;
  r := gridquake.duel60_challenge(b); d3 := (r->'duel'->>'id')::uuid;
  if r->>'status'='ok' and d3 <> d2 then ok:=ok+1; else bad:=bad+1; o:=o||' E12'; end if;
  update gridquake.duels set created_at = now() - interval '25 hours' where id = d3;
  perform set_config('request.jwt.claims', jb::text, true);
  r := gridquake.duel60_submit(d3, 100, array[0,100]);
  if r->>'status'='closed' and r->'duel'->>'state'='expired' then ok:=ok+1; else bad:=bad+1; o:=o||' E13'; end if;

  -- a random duel older than 23 hours, or one whose owner started 3+ minutes ago without a score, is not joined
  perform set_config('request.jwt.claims', ja::text, true);
  r := gridquake.duel60_random(); d1 := (r->>'id')::uuid;
  update gridquake.duels set created_at = now() - interval '10 minutes' where id = d1;
  perform set_config('request.jwt.claims', jc::text, true);
  r := gridquake.duel60_random();
  if (r->>'id')::uuid <> d1 and r->>'opponent_id' is null then ok:=ok+1; else bad:=bad+1; o:=o||' E14'; end if;
  -- c cannot touch a duel of a and b
  r := gridquake.duel60_cancel(d3);
  if r->>'status'='unknown' then ok:=ok+1; else bad:=bad+1; o:=o||' E15'; end if;

  r := gridquake.duel60_submit((r->>'id')::uuid, 100, array_fill(1, array[62]));
  if r->>'status'='rejected' then ok:=ok+1; else bad:=bad+1; o:=o||' E16'; end if;
  r := gridquake.push_register('kort');
  x := gridquake.push_register(repeat('t', 40));
  if r->>'status'='rejected' and x->>'status'='ok' and exists (select 1 from gridquake.push_tokens where token = repeat('t', 40) and player_id = c)
    then ok:=ok+1; else bad:=bad+1; o:=o||' E17'; end if;
  raise exception 'DUEL60TEST ok=% fout=% %', ok, bad, o;
end $$;

-- Push messages (gq17): a challenge goes once to the friend, the result once to the other player, in their language.
-- Expected: "PUSHTEST ok=6 fout=0".
do $$
declare a uuid := gen_random_uuid(); b uuid := gen_random_uuid(); r jsonb; o text := ''; ok int := 0; bad int := 0; d uuid;
  ja jsonb := json_build_object('sub', a, 'role','authenticated'); jb jsonb := json_build_object('sub', b, 'role','authenticated');
begin
  insert into auth.users(id, instance_id, aud, role, is_anonymous, created_at, updated_at) values
    (a,'00000000-0000-0000-0000-000000000000','authenticated','authenticated',true,now(),now()),
    (b,'00000000-0000-0000-0000-000000000000','authenticated','authenticated',true,now(),now());
  perform set_config('request.jwt.claims', jb::text, true); perform public.gq_register('Pub' || substr(md5(random()::text),1,8), 'fr');
  perform gridquake.push_register('token-b-' || repeat('x', 30));
  perform set_config('request.jwt.claims', ja::text, true); perform public.gq_register('Pua' || substr(md5(random()::text),1,8), 'nl');
  insert into gridquake.friendships (player_id, friend_id) values (a, b), (b, a);
  d := (gridquake.duel60_challenge(b)->'duel'->>'id')::uuid;
  r := gridquake.push_claim(d, a);
  if jsonb_array_length(r)=1 and r->0->>'kind'='challenge' and (r->0->>'to')::uuid=b and r->0->>'lang'='fr' and r->0->'tokens'->>0 like 'token-b-%' then ok:=ok+1; else bad:=bad+1; o:=o||' P1 '||r::text; end if;
  r := gridquake.push_claim(d, a);
  if jsonb_array_length(r)=0 then ok:=ok+1; else bad:=bad+1; o:=o||' P2'; end if;
  r := gridquake.push_claim(d, b);
  if jsonb_array_length(r)=0 then ok:=ok+1; else bad:=bad+1; o:=o||' P3'; end if;
  perform gridquake.duel60_submit(d, 800, array[0,800]);
  perform set_config('request.jwt.claims', jb::text, true);
  perform gridquake.duel60_submit(d, 1200, array[0,1200]);
  r := gridquake.push_claim(d, b);
  if jsonb_array_length(r)=1 and r->0->>'kind'='result' and (r->0->>'to')::uuid=a and (r->0->>'mine')::int=800 and (r->0->>'theirs')::int=1200 and r->0->>'lang'='nl' then ok:=ok+1; else bad:=bad+1; o:=o||' P4 '||r::text; end if;
  r := gridquake.push_claim(d, a);
  if jsonb_array_length(r)=0 then ok:=ok+1; else bad:=bad+1; o:=o||' P5'; end if;
  perform gridquake.push_forget('token-b-' || repeat('x', 30));
  if not exists (select 1 from gridquake.push_tokens where player_id = b) then ok:=ok+1; else bad:=bad+1; o:=o||' P6'; end if;
  raise exception 'PUSHTEST ok=% fout=% %', ok, bad, o;
end $$;
