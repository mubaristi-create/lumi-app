-- Release 29: server-authoritative daily cap, lifetime balance, opt-in SSV bonus.
alter table public.wallets add column if not exists lifetime_balance bigint not null default 0;
update public.wallets w set lifetime_balance=greatest(0,w.balance,coalesce((select sum(delta) from public.point_ledger l where l.user_id=w.user_id and l.source<>'admin_reset'),w.balance));
create table public.lumi_point_receipts(user_id uuid not null references public.user_profiles(id) on delete cascade,event_key text not null,source text not null,requested integer not null,credited integer not null,created_at timestamptz not null default clock_timestamp(),primary key(user_id,event_key));
alter table public.lumi_point_receipts enable row level security;
revoke all on public.lumi_point_receipts from public,anon,authenticated;
create table public.lumi_lumi_ad_rewards(user_id uuid primary key references public.user_profiles(id) on delete cascade,next_at timestamptz not null);
alter table public.lumi_lumi_ad_rewards enable row level security;
revoke all on public.lumi_lumi_ad_rewards from public,anon,authenticated;
update public.lumi_control_settings set data=data||'{"daily_lumi_limit":5500,"lumi_ad_amount":300,"lumi_ad_cooldown_seconds":7200,"lumi_ad_enabled":true,"welcome_lumi":200}',version=version+1 where id;
create index if not exists point_ledger_daily_user on public.point_ledger(user_id,created_at) include(delta,source);
create or replace function public.apply_verified_points(p_user_id uuid,p_delta integer,p_source text,p_event_key text) returns bigint language plpgsql security definer set search_path='' as $$
declare bal bigint;prior public.lumi_point_receipts%rowtype;old public.point_ledger%rowtype;actual integer;used bigint;lim integer;
begin
if p_delta is null or p_delta=0 or abs(p_delta::bigint)>100000 then raise exception 'Invalid point change';end if;
if p_source is null or char_length(p_source)not between 1 and 60 or p_event_key is null or char_length(p_event_key)not between 1 and 160 then raise exception 'Invalid event';end if;
perform public.lumi_ensure_wallet_week(p_user_id);select balance into bal from public.wallets where user_id=p_user_id for update;if not found then raise exception 'Wallet not found';end if;
select *into prior from public.lumi_point_receipts where user_id=p_user_id and event_key=p_event_key;
if found then if prior.requested<>p_delta or prior.source<>p_source then raise exception 'Event conflict';end if;return bal;end if;
select *into old from public.point_ledger where user_id=p_user_id and event_key=p_event_key;
if found then if old.delta<>p_delta or old.source<>p_source then raise exception 'Event conflict';end if;return bal;end if;
actual=p_delta;
if p_delta>0 and p_source not in('admin_adjustment','admin_reset')then
lim=public.lumi_rule('daily_lumi_limit',5500);
select coalesce(sum(greatest(delta,0)),0) into used from public.point_ledger where user_id=p_user_id and source not in('admin_adjustment','admin_reset') and created_at>=date_trunc('day',clock_timestamp() at time zone 'Asia/Baku')at time zone 'Asia/Baku';
actual=least(p_delta,greatest(0,lim-used));end if;
if p_source='admin_adjustment' then if (select lifetime_balance from public.wallets where user_id=p_user_id)+actual<0 then raise exception 'Insufficient lifetime points';end if;elsif bal+actual<0 then raise exception 'Insufficient points';end if;
insert into public.lumi_point_receipts(user_id,event_key,source,requested,credited)values(p_user_id,p_event_key,p_source,p_delta,actual);
if actual<>0 then
update public.wallets set balance=greatest(0,balance+actual),lifetime_balance=greatest(0,lifetime_balance+case when p_source='admin_reset' then 0 else actual end),updated_at=clock_timestamp()where user_id=p_user_id returning balance into bal;
insert into public.point_ledger(user_id,delta,source,event_key,created_at)values(p_user_id,actual,p_source,p_event_key,clock_timestamp());end if;
return bal;end;$$;
revoke all on function public.apply_verified_points(uuid,integer,text,text) from public,anon,authenticated;
CREATE OR REPLACE FUNCTION public.lumi_platform_state()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid=public.require_lumi_player();r public.lumi_rounds%rowtype;finished public.lumi_rounds%rowtype;s public.lumi_competition_schedule%rowtype;enabled boolean;state text;begin
 perform public.lumi_current_round();select *into s from public.lumi_competition_schedule where id;
 select *into r from public.lumi_rounds where status='active'and starts_at<=clock_timestamp()and ends_at>clock_timestamp()order by starts_at desc limit 1;
 enabled=coalesce((select(data->>'competition_enabled')::boolean from public.lumi_control_settings where id),false);
 state=case when not enabled then 'disabled'when r.id is not null then 'active'when s.starts_at>clock_timestamp()then 'scheduled'else 'finished'end;
 select *into finished from public.lumi_rounds where selection_mode='top3'and finalized_at is not null and prize_enabled order by ends_at desc limit 1;
 return jsonb_build_object('lifetime_balance',(select lifetime_balance from public.wallets where user_id=u),'daily_limit',public.lumi_rule('daily_lumi_limit',5500),'daily_earned',(select coalesce(sum(greatest(delta,0)),0) from public.point_ledger where user_id=u and source not in('admin_adjustment','admin_reset') and created_at>=date_trunc('day',clock_timestamp() at time zone 'Asia/Baku')at time zone 'Asia/Baku'),'lumi_ad_next_at',(select next_at from public.lumi_lumi_ad_rewards where user_id=u),'rules',(select data from public.lumi_control_settings where id),'version',(select version from public.lumi_control_settings where id),
 'round',case when r.id is null then null else to_jsonb(r)||jsonb_build_object('prize_enabled',enabled and r.prize_enabled)end,
 'competition',jsonb_build_object('status',state,'enabled',enabled,'next_starts_at',s.starts_at,'next_ends_at',s.ends_at,'gap_days',s.gap_days,'auto_repeat',s.auto_repeat),
 'results_round',case when finished.id is null then null else to_jsonb(finished)end,
 'week_points',coalesce((select points from public.lumi_week_scores where user_id=u and round_id=r.id),0),
 'my_rank',(select(q->>'place')::int from jsonb_array_elements(public.lumi_rankings())q where(q->>'mine')::boolean),
 'coins',coalesce((select coins from public.eyo_players where user_id=u),80),'ad_next_at',(select next_at from public.lumi_ad_rewards where user_id=u),'server_now',clock_timestamp(),
 'badge',(select to_jsonb(b)from public.lumi_badges b where user_id=u),
 'winners',coalesce((select jsonb_agg(jsonb_build_object('place',w.place,'username',p.username,'points',w.points,'avatar_index',p.avatar_index,'avatar_path',p.avatar_path,'created_at',w.created_at)order by w.place)from public.lumi_round_results w join public.user_profiles p on p.id=w.user_id where w.round_id=finished.id),'[]'::jsonb),
 'my_winner',(select to_jsonb(w)from public.lumi_round_results w where w.round_id=finished.id and w.user_id=u));end;$function$;

CREATE OR REPLACE FUNCTION public.lumi_admin_user_balances(p_user uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare result jsonb;
begin
 if not public.is_lumi_admin() then raise exception 'Admin access required' using errcode='42501'; end if;
 select jsonb_build_object('lifetime_balance',(select lifetime_balance from public.wallets where user_id=p.id),'id',p.id,'balance',w.balance,'coins',coalesce(e.coins,80),
  'hints',coalesce(e.hints,2),'unlocked',coalesce(e.unlocked,1),
  'week_points',w.balance)
 into result from public.user_profiles p join public.lumi_current_balances w on w.user_id=p.id
 left join public.eyo_players e on e.user_id=p.id where p.id=p_user;
 if result is null then raise exception 'User not found'; end if;
 return result;
end;$function$;

CREATE OR REPLACE FUNCTION public.provision_user()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_name text;
begin
  v_name=left(trim(coalesce(new.raw_user_meta_data->>'username','')),30);
  if char_length(v_name)<3 then v_name='oyuncu_'||left(replace(new.id::text,'-',''),10);end if;
  insert into public.user_profiles(id,username,first_name,last_name,phone)
  values(new.id,v_name,left(coalesce(new.raw_user_meta_data->>'first_name',''),80),left(coalesce(new.raw_user_meta_data->>'last_name',''),80),left(coalesce(new.raw_user_meta_data->>'phone',''),30));
  insert into public.wallets(user_id) values(new.id);
  if public.lumi_rule('welcome_lumi',200)>0 then perform public.apply_verified_points(new.id,public.lumi_rule('welcome_lumi',200),'welcome','welcome:v29');end if; return new;
end;$function$;

create or replace function public.attribute_referral() returns trigger language plpgsql security definer set search_path='' as $$begin return new;end;$$;
CREATE OR REPLACE FUNCTION public.lumi_competition_credit()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare rid uuid;total bigint;other record;r public.lumi_rounds%rowtype;begin
 if new.source in('ad_lumi','welcome')then return new;end if; rid=public.lumi_current_round();if rid is null then return new;end if;
 select *into r from public.lumi_rounds where id=rid for update;
 if new.created_at<r.starts_at or new.created_at>=r.ends_at then return new;end if;
 insert into public.lumi_week_scores(round_id,user_id,points)values(rid,new.user_id,greatest(0,new.delta))
 on conflict(round_id,user_id)do update set points=greatest(0,public.lumi_week_scores.points+new.delta),updated_at=clock_timestamp();
 if new.delta>0 and exists(select 1 from public.user_profiles where id=new.user_id and leaderboard_visible and not is_suspended and not deletion_pending)then
  for other in with ranks as(select s.user_id,
   row_number()over(order by s.points desc,p.created_at,p.id)::integer as current_rank,
   row_number()over(order by(s.points-case when s.user_id=new.user_id then new.delta else 0 end)desc,p.created_at,p.id)::integer as previous_rank
   from public.lumi_week_scores s join public.user_profiles p on p.id=s.user_id where s.round_id=rid and p.leaderboard_visible and not p.is_suspended and not p.deletion_pending)
   select *from ranks where current_rank<>previous_rank and(user_id=new.user_id or current_rank>previous_rank)
  loop perform public.lumi_rank_event(other.user_id,rid,other.previous_rank,other.current_rank,new.id::text);end loop;
 end if;return new;end;$function$;

do $$declare c text;begin select conname into c from pg_constraint where conrelid='public.lumi_admob_requests'::regclass and contype='c' and pg_get_constraintdef(oid)like '%placement%';execute format('alter table public.lumi_admob_requests drop constraint %I',c);end;$$;
alter table public.lumi_admob_requests add constraint lumi_admob_placement_v29 check(placement in('eyo_coins','block_revive','tiles_shuffle','tiles_hint','tiles_undo','cat_revive','sudoku_revive','lumi_bonus'));
CREATE OR REPLACE FUNCTION public.lumi_rewarded_start(p_placement text, p_context uuid DEFAULT NULL::uuid, p_request uuid DEFAULT NULL::uuid, p_ad_unit text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$declare u uuid=public.require_lumi_player();r public.lumi_admob_requests%rowtype;unit text;n integer;begin
 if p_request is null or p_placement not in('eyo_coins','block_revive','tiles_shuffle','tiles_hint','tiles_undo','cat_revive','sudoku_revive','lumi_bonus')then raise exception 'Invalid placement';end if;
 if not coalesce((select(data->>'ads_enabled')::boolean and(data->>'ad_ssv_enabled')::boolean from public.lumi_control_settings where id),false)then raise exception 'SSV unavailable';end if;
 perform public.lumi_rate_guard('admob-start',12,60);perform 1 from public.wallets where user_id=u for update;
 select *into r from public.lumi_admob_requests where user_id=u and client_request=p_request;if found then if r.placement<>p_placement or r.context_id is distinct from p_context then raise exception 'Request conflict';end if;
 else
 if p_placement='lumi_bonus' then if not coalesce((select(data->>'lumi_ad_enabled')::boolean from public.lumi_control_settings where id),true) then raise exception 'Bonus disabled';end if;if exists(select 1 from public.lumi_lumi_ad_rewards where user_id=u and next_at>clock_timestamp()) then raise exception 'Bonus cooldown';end if;end if; if p_placement='eyo_coins'and exists(select 1 from public.lumi_ad_rewards where user_id=u and next_at>clock_timestamp())then raise exception 'Bonus cooldown';end if;
 if p_placement in('block_revive','cat_revive')and not exists(select 1 from public.game_runs where id=p_context and user_id=u and game=case when p_placement='block_revive'then 'block'else 'sillycat'end and status='completed'and not coalesce((state->>'won')::boolean,false)and not(state?'revive_request'))then raise exception 'Invalid checkpoint';end if;
 if p_placement='sudoku_revive'and not exists(select 1 from lumi_sudoku.runs where id=p_context and user_id=u and status='lost'and revive_receipt is null)then raise exception 'Invalid Sudoku context';end if;
 if p_placement in('tiles_shuffle','tiles_hint','tiles_undo')and not exists(select 1 from public.tiles_runs where id=p_context and user_id=u)then raise exception 'Invalid Tiles context';end if;
 select *into r from public.lumi_admob_requests where user_id=u and placement=p_placement and context_id is not distinct from p_context and ad_unit=coalesce(p_ad_unit,'ca-app-pub-3940256099942544/5224354917')and (status='pending' or (status='verified' and p_placement not in('eyo_coins','lumi_bonus')))and created_at>clock_timestamp()-interval '30 minutes'order by created_at desc limit 1;
 if not found then select ad_unit into unit from public.lumi_admob_units where enabled and ad_unit=coalesce(p_ad_unit,'ca-app-pub-3940256099942544/5224354917');if unit is null then raise exception 'Unknown unit';end if;n=case when p_placement='eyo_coins'then public.lumi_rule('ad_bonus_coins',100)when p_placement='lumi_bonus'then public.lumi_rule('lumi_ad_amount',300)else 1 end;insert into public.lumi_admob_requests(user_id,client_request,placement,context_id,amount,ad_unit)values(u,p_request,p_placement,p_context,n,unit)returning *into r;end if;end if;
 return jsonb_build_object('id',r.id,'user_id',u,'status',r.status,'placement',r.placement,'test_mode',(select test_mode from public.lumi_admob_units where ad_unit=r.ad_unit));end;$function$;

CREATE OR REPLACE FUNCTION public.lumi_admob_complete(p_id uuid, p_user uuid, p_unit text, p_transaction text, p_timestamp bigint, p_provider_amount integer, p_provider_item text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare r public.lumi_admob_requests%rowtype;moment timestamptz=to_timestamp(p_timestamp/1000.0);begin
 if p_id is null or p_user is null or p_unit is null or p_timestamp is null or p_provider_amount is null or p_transaction is null or length(p_transaction)not between 1 and 160 or p_provider_amount not between 1 and 100000 or length(coalesce(p_provider_item,''))not between 1 and 100 then raise exception 'Invalid signed reward';end if;
 select * into r from public.lumi_admob_requests where id=p_id;if not found or r.user_id<>p_user then raise exception 'Reward owner mismatch';end if;
 perform 1 from public.wallets where user_id=r.user_id for update;
 select * into r from public.lumi_admob_requests where id=p_id for update;
 if (r.ad_unit<>p_unit and split_part(r.ad_unit,'/',2)<>p_unit)or not exists(select 1 from public.lumi_admob_units where ad_unit=r.ad_unit and enabled)then raise exception 'Reward unit mismatch';end if;
 if r.status in('verified','consumed')then if r.transaction_id<>p_transaction then raise exception 'Receipt conflict';end if;return jsonb_build_object('id',r.id,'status',r.status);end if;
 if moment<r.created_at-interval '30 seconds' or moment>r.created_at+interval '30 minutes' or moment>clock_timestamp()+interval '1 minute' or moment<clock_timestamp()-interval '24 hours'then raise exception 'Signed reward expired';end if;
 if exists(select 1 from public.user_profiles where id=r.user_id and is_suspended)then raise exception 'Account unavailable';end if;
 update public.lumi_admob_requests set status='verified',transaction_id=p_transaction,verified_at=clock_timestamp()where id=r.id;
 if r.placement='lumi_bonus' then
if not exists(select 1 from public.lumi_lumi_ad_rewards where user_id=r.user_id and next_at>clock_timestamp()) then
perform public.apply_verified_points(r.user_id,r.amount,'ad_lumi','ad-lumi:'||r.id);
insert into public.lumi_lumi_ad_rewards(user_id,next_at)values(r.user_id,clock_timestamp()+make_interval(secs=>public.lumi_rule('lumi_ad_cooldown_seconds',7200)))on conflict(user_id)do update set next_at=excluded.next_at;
end if;
end if;
if r.placement='eyo_coins' then
  insert into public.eyo_players(user_id)values(r.user_id)on conflict do nothing;
  insert into public.lumi_coin_ledger(user_id,delta,source,event_key)values(r.user_id,r.amount,'admob_ssv','google:'||p_transaction);
  update public.eyo_players set coins=coins+r.amount where user_id=r.user_id;
  insert into public.lumi_ad_rewards(user_id,claimed,next_at)values(r.user_id,true,clock_timestamp()+make_interval(secs=>public.lumi_rule('ad_bonus_cooldown_seconds',900)))on conflict(user_id)do update set claimed=true,next_at=excluded.next_at;
 end if;
 return jsonb_build_object('id',r.id,'status','verified');
end;$function$;

CREATE OR REPLACE FUNCTION public.lumi_rank_event(p_user uuid, p_round uuid, p_old integer, p_new integer, p_event text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare s public.lumi_rank_notice_state%rowtype;pref public.lumi_notification_preferences%rowtype;k text;c jsonb;who text;begin
 insert into public.lumi_rank_notice_state(round_id,user_id,baseline_rank,current_rank)values(p_round,p_user,p_old,p_new)on conflict do nothing;
 select * into s from public.lumi_rank_notice_state where round_id=p_round and user_id=p_user for update;
 update public.lumi_rank_notice_state set current_rank=p_new,baseline_rank=least(baseline_rank,p_new) where round_id=p_round and user_id=p_user;
 select * into pref from public.lumi_notification_preferences where user_id=p_user;
 if pref.ranking=false then return;end if;
 k=case when p_new=1 and p_old>1 then 'leader_gained' when p_old=1 and p_new>1 then 'leader_lost' when p_new>p_old then 'rank_drop' else null end;
 if k is null or s.last_notice>clock_timestamp()-interval '30 minutes' or
 (select count(*)from public.user_notifications where user_id=p_user and event_key like 'rank:%' and created_at>clock_timestamp()-interval '24 hours')>=6 then return;end if;
 c=public.lumi_event_copy(k,coalesce(pref.locale,'az'),p_new);
 if p_new>p_old and coalesce(pref.locale,'az')='az' then
select p.username into who from public.point_ledger l join public.user_profiles p on p.id=l.user_id where l.id::text=p_event and p.leaderboard_visible and not p.is_suspended;
c=jsonb_build_object('title',coalesce(who,'Bir oyunçu')||' səni sıralamada keçdi!','body','Hazırda '||p_new||'-ci yerdəsən. Ruhdan düşmə, oynamağa davam et və mövqeyini yüksəlt!');end if;
perform public.lumi_notice(p_user,c->>'title',c->>'body','rank:'||p_round||':'||p_event||':'||k);
 update public.lumi_rank_notice_state set baseline_rank=p_new,last_notice=clock_timestamp() where round_id=p_round and user_id=p_user;
end;$function$;

CREATE OR REPLACE FUNCTION public.eyo_credit(p_user uuid, p_wanted integer, p_source text, p_event text)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$declare lim integer;used integer;n integer;begin
select(data->>'daily_limit')::integer into lim from public.eyo_config where id;
select coalesce(sum(delta),0)::integer into used from public.point_ledger where user_id=p_user and source like 'eyo_%' and(created_at at time zone 'Asia/Baku')::date=public.eyo_day();n=greatest(0,least(p_wanted,lim-used));if n>0 then perform public.apply_verified_points(p_user,n,p_source,p_event);end if;if n>0 then select credited into n from public.lumi_point_receipts where user_id=p_user and event_key=p_event;end if;return coalesce(n,0);end;$function$;
CREATE OR REPLACE FUNCTION public.game_session_event(p_id uuid, p_sequence integer, p_kind text, p_data jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
       declare u uuid=public.require_lumi_player();s public.game_runs%rowtype;st jsonb;t timestamptz=clock_timestamp();age numeric;cnt integer;oldcnt integer;bonus integer=0;l integer;r integer;c integer;i integer;j integer;n integer;qty integer;prevroad integer;rows integer[]='{}';cols integer[]='{}';b jsonb;p jsonb;q jsonb;cell jsonb;shape jsonb;sunidx integer;won boolean=false;lost boolean=false;v_score integer;v_combo integer;v_lines integer;
       begin
       perform 1 from public.wallets where user_id=u for update;
       select * into s from public.game_runs where id=p_id and user_id=u for update;if not found then raise exception 'Session not found';end if;
       if p_sequence<=s.last_sequence then return public.game_session_result(p_id)||jsonb_build_object('accepted',true,'duplicate',true);end if;
       if s.status<>'active' then return public.game_session_result(p_id)||jsonb_build_object('accepted',false);end if;
       if p_sequence is null or p_sequence<>s.last_sequence+1 then raise exception 'Invalid sequence';end if;
       if not exists(select 1 from public.app_settings where key='games' and (value->>s.game)::boolean) or exists(select 1 from public.app_settings where key='general' and (value->>'maintenance')::boolean) then return public.game_session_result(p_id)||jsonb_build_object('accepted',false,'reason','disabled');end if;
       perform public.lumi_rate_guard('game-event',1200,60);
       if t-s.started_at>interval '2 hours' then update public.game_runs set status='expired',finished_at=t where id=s.id;return public.game_session_result(p_id)||jsonb_build_object('accepted',false,'reason','expired');end if;
       st=s.state;age=extract(epoch from(t-s.started_at));oldcnt=coalesce((st->>'count')::integer,0);
       if p_kind='end' then lost=true;
       elsif s.game='flappy' then
       if p_kind='pass' then cnt=oldcnt+1;if cnt>8+age*5 then raise exception 'Invalid flight pace';end if;bonus=(cnt/public.lumi_rule('flappy_every',1)-oldcnt/public.lumi_rule('flappy_every',1))*public.lumi_rule('flappy_points',1);st=st||jsonb_build_object('count',cnt);
       elsif p_kind='sun' then cnt=coalesce((st->>'suns')::integer,0)+1;if cnt>(oldcnt+1)/12 then raise exception 'Invalid sun';end if;bonus=public.lumi_rule('flappy_sun',3);st=st||jsonb_build_object('suns',cnt);else raise exception 'Invalid flight event';end if;
       elsif s.game='tower' and p_kind='cube' then
       cnt=oldcnt+1;if cnt>4+age*5 then raise exception 'Invalid tower pace';end if;if (p_data->>'overlap')::numeric<=0 or (p_data->>'overlap')::numeric>1 or (p_data->>'overlap') is null then raise exception 'Invalid overlap';end if;bonus=(cnt/public.lumi_rule('tower_every',1)-oldcnt/public.lumi_rule('tower_every',1))*public.lumi_rule('tower_points',1);st=st||jsonb_build_object('count',cnt);
       elsif s.game='fruit' and p_kind='cut' then
       qty=(p_data->>'count')::integer;if qty is null or qty<1 or qty>8 then raise exception 'Invalid fruit count';end if;cnt=oldcnt+qty;if cnt>8+age*7 then raise exception 'Invalid fruit pace';end if;bonus=(cnt/public.lumi_rule('fruit_every',5)-oldcnt/public.lumi_rule('fruit_every',5))*public.lumi_rule('fruit_points',1);st=st||jsonb_build_object('count',cnt);
       elsif s.game='sillycat' then
       l=(st->>'level')::integer;prevroad=(st->>'road')::integer;
       if p_kind='road' then r=(p_data->>'road')::integer;if r is null or r<>prevroad+1 or r>least(10,l) then raise exception 'Invalid road';end if;cnt=coalesce((st->>'total')::integer,0)+1;if cnt>4+age*6 then raise exception 'Invalid crossing pace';end if;bonus=(least(public.lumi_rule('cat_level_cap',5),r)-least(public.lumi_rule('cat_level_cap',5),prevroad))*public.lumi_rule('cat_road_points',1);st=st||jsonb_build_object('road',r,'total',cnt);
       elsif p_kind='level' then if prevroad<>least(10,l) then raise exception 'Roads not complete';end if;st=st||jsonb_build_object('level',l+1,'road',0);else raise exception 'Invalid cat event';end if;
       elsif s.game='block' then
       b=st->'grid';p=st->'pieces';l=(st->>'level')::integer;
       if p_kind='sun' then
       if l%2<>0 or (st->>'sun_spawned')::boolean or age<2 then return public.game_session_result(p_id)||jsonb_build_object('accepted',false);end if;
       for i in 0..63 loop if (b->>i)::integer=-1 then st=st||jsonb_build_object('sun_spawned',true,'sun_index',i,'sun_expires',t+interval '3 seconds');exit;end if;end loop;
       elsif p_kind='place' then
       i=(p_data->>'slot')::integer;r=(p_data->>'row')::integer;c=(p_data->>'col')::integer;if i is null or i<0 or i>2 or r is null or c is null then raise exception 'Invalid placement';end if;q=p->i;if q='null'::jsonb or q is null then raise exception 'Piece used';end if;shape=q->'cells';if not public.block_fits(b,shape,r,c) then raise exception 'Piece does not fit';end if;
       sunidx=(st->>'sun_index')::integer;
       for cell in select value from jsonb_array_elements(shape) loop j=(r+(cell->>0)::integer)*8+c+(cell->>1)::integer;b=jsonb_set(b,array[j::text],q->'color');if j=sunidx and not (st->>'sun_used')::boolean and (st->>'sun_expires')::timestamptz>t then bonus=public.lumi_rule('block_sun',1);st=st||jsonb_build_object('sun_used',true);end if;end loop;
       p=jsonb_set(p,array[i::text],'null'::jsonb);
       for r in 0..7 loop cnt=0;for c in 0..7 loop if (b->>(r*8+c))::integer<>-1 then cnt=cnt+1;end if;end loop;if cnt=8 then rows=array_append(rows,r);end if;end loop;
       for c in 0..7 loop cnt=0;for r in 0..7 loop if (b->>(r*8+c))::integer<>-1 then cnt=cnt+1;end if;end loop;if cnt=8 then cols=array_append(cols,c);end if;end loop;
       n=coalesce(array_length(rows,1),0)+coalesce(array_length(cols,1),0);v_combo=case when n>0 then (st->>'combo')::integer+1 else 0 end;v_score=(st->>'score')::integer+jsonb_array_length(shape)*10+case when n>0 then n*80+case when n>1 then n*30 else 0 end+greatest(0,v_combo-1)*20 else 0 end;v_lines=(st->>'lines')::integer+n;
       for r in 0..7 loop for c in 0..7 loop if r=any(rows) or c=any(cols) then b=jsonb_set(b,array[(r*8+c)::text],'-1');end if;end loop;end loop;
       won=v_lines>=(st->>'target')::integer;if won then bonus=bonus+public.lumi_rule('block_points',1);else if p='[null,null,null]'::jsonb then p=public.block_deal(b,l);end if;lost=not public.block_possible(b,p);end if;
       st=st||jsonb_build_object('grid',b,'pieces',p,'lines',v_lines,'score',v_score,'combo',v_combo,'moves',(st->>'moves')::integer+1,'won',won);
       else raise exception 'Invalid block event';end if;
       else raise exception 'Invalid game event';end if;
       if bonus>0 then perform public.apply_verified_points(u,bonus,s.game,s.game||':'||s.id::text||':'||p_sequence::text); select credited into bonus from public.lumi_point_receipts where user_id=u and event_key=s.game||':'||s.id::text||':'||p_sequence::text;end if;
       update public.game_runs set state=st,last_sequence=p_sequence,last_event_at=t,verified_points=verified_points+bonus,status=case when won or lost then 'completed' else 'active' end,finished_at=case when won or lost then t else null end where id=s.id;
       return public.game_session_result(s.id)||jsonb_build_object('accepted',true,'reward',bonus);
       end;$function$;
CREATE OR REPLACE FUNCTION public.daily_bonus_tap(p_run_id uuid, p_sequence integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_id uuid;v_run public.game_runs%rowtype;v_now timestamptz;v_limit integer;v_state jsonb;v_balance bigint;v_reward integer;
begin
v_id=public.require_lumi_player();perform 1 from public.wallets where user_id=v_id for update;
select * into v_run from public.game_runs where id=p_run_id and user_id=v_id and game='daily' for update;
if not found then raise exception 'Bonus session not found';end if;
v_now=clock_timestamp();v_state=public.daily_bonus_status();
if not (v_state->>'enabled')::boolean then return v_state||jsonb_build_object('accepted',false,'reason','disabled');end if;
if p_sequence is null or p_sequence<1 then raise exception 'Invalid event sequence';end if;
if p_sequence<=v_run.last_sequence then return v_state||jsonb_build_object('accepted',false,'reason','duplicate');end if;
if v_run.status<>'active' or v_run.expires_at is null or v_now>=v_run.expires_at then
update public.game_runs set status='completed',finished_at=coalesce(finished_at,v_now) where id=v_run.id and status='active';return public.daily_bonus_status()||jsonb_build_object('accepted',false,'reason','ended');end if;
if p_sequence<>v_run.last_sequence+1 then return v_state||jsonb_build_object('accepted',false,'reason','sequence');end if;
-- At most one event per 60ms; use server receipt time, not client timestamps.
if v_run.last_event_at is not null and v_now-v_run.last_event_at<interval '60 milliseconds' then return v_state||jsonb_build_object('accepted',false,'reason','rate','retry_after_ms',60);end if;
v_limit=least(1500,ceil(extract(epoch from(v_run.expires_at-v_run.started_at))*1000/60)::integer);
if v_run.last_sequence>=v_limit then return v_state||jsonb_build_object('accepted',false,'reason','limit');end if;
v_reward=public.lumi_rule('daily_tap_points',1); if v_reward>0 then v_balance=public.apply_verified_points(v_id,v_reward,'daily_bonus','daily:'||v_run.id::text||':'||p_sequence::text);select credited into v_reward from public.lumi_point_receipts where user_id=v_id and event_key='daily:'||v_run.id::text||':'||p_sequence::text;end if;
update public.game_runs set last_sequence=p_sequence,last_event_at=v_now,verified_points=verified_points+v_reward where id=v_run.id;
return public.daily_bonus_status()||jsonb_build_object('accepted',true);
end;$function$;
CREATE OR REPLACE FUNCTION public.sudoku_action(p_id uuid, p_request uuid, p_kind text, p_cell integer DEFAULT NULL::integer, p_value integer DEFAULT NULL::integer, p_receipt uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid=public.require_lumi_player();r lumi_sudoku.runs%rowtype;p lumi_sudoku.puzzles%rowtype;e lumi_sudoku.events%rowtype;ad public.lumi_admob_requests%rowtype;correct boolean;old integer[];oldnotes jsonb;i integer;n integer;begin
 if p_request is null or p_kind is null or p_kind not in('enter','erase','undo','hint','note','pause','resume','revive')then raise exception 'Invalid action';end if;
 perform 1 from public.wallets where user_id=u for update;
 select *into r from lumi_sudoku.runs where id=p_id and user_id=u for update;if not found then raise exception 'Sessiya tapılmadı';end if;
 select *into e from lumi_sudoku.events where user_id=u and request_id=p_request;
 if found then if e.run_id is distinct from p_id or e.kind is distinct from p_kind or e.cell is distinct from p_cell or e.value is distinct from p_value or e.receipt is distinct from p_receipt then raise exception 'Request conflict';end if;return lumi_sudoku.packet(r.id);end if;
 perform public.lumi_rate_guard('sudoku-action',240,60);
 if exists(select 1 from public.app_settings where key='general'and(value->>'maintenance')::boolean)then raise exception 'Texniki fasilə';end if;
 select *into p from lumi_sudoku.puzzles where id=r.puzzle_id;
 if p_kind='revive'then
  select *into ad from public.lumi_admob_requests where id=p_receipt and user_id=u for update;
  if not found or ad.placement<>'sudoku_revive'or ad.context_id is distinct from p_id or ad.status not in('verified','consumed')then raise exception 'Təsdiqlənmiş reklam tələb olunur';end if;
  if r.revive_receipt=p_receipt then return lumi_sudoku.packet(r.id);end if;
  if r.status<>'lost'or r.revive_receipt is not null or ad.status<>'verified'then raise exception 'Davam artıq istifadə edilib';end if;
  r.revive_receipt=p_receipt;r.mistakes=0;r.status='active';r.paused=false;r.resumed_at=clock_timestamp();
  update public.lumi_admob_requests set status='consumed'where id=p_receipt;
 else
  if r.status<>'active'then raise exception 'Sessiya aktiv deyil';end if;
  if p_kind='pause'then
   if not r.paused then r.elapsed=r.elapsed+greatest(0,extract(epoch from clock_timestamp()-r.resumed_at)::integer);r.paused=true;end if;
  elsif p_kind='resume'then
   if r.paused then r.resumed_at=clock_timestamp();r.paused=false;end if;
  else
   if r.paused then raise exception 'Oyun fasilədədir';end if;
   if p_kind='undo'then
    n=jsonb_array_length(r.history);if n>0 then select array_agg(value::integer order by ord)into r.board from jsonb_array_elements_text(r.history->(n-1)->'board')with ordinality t(value,ord);r.notes=r.history->(n-1)->'notes';r.history=r.history-(n-1);end if;
   else
    if p_cell is null or p_cell not between 0 and 80 or p.puzzle[p_cell+1]<>0 then raise exception 'Xana dəyişdirilə bilməz';end if;
    i=p_cell+1;old=r.board;oldnotes=r.notes;
    if p_kind='note'then
     if r.board[i]<>0 or p_value is null or p_value not between 1 and 9 then raise exception 'Qeyd düzgün deyil';end if;
     if (r.notes->p_cell)@>to_jsonb(array[p_value])then select coalesce(jsonb_agg(value),'[]'::jsonb)into oldnotes from jsonb_array_elements(r.notes->p_cell)where value<>to_jsonb(p_value);else oldnotes=(r.notes->p_cell)||to_jsonb(p_value);end if;
     r.notes=jsonb_set(r.notes,array[p_cell::text],oldnotes);oldnotes= (select notes from lumi_sudoku.runs where id=r.id);
    elsif p_kind='erase'then r.board[i]=0;r.notes=jsonb_set(r.notes,array[p_cell::text],'[]'::jsonb);
    elsif p_kind='hint'then
     if r.hints<=0 or r.board[i]<>0 then raise exception 'İpucu əlçatan deyil';end if;
     r.hints=r.hints-1;r.board[i]=p.solution[i];
    else
     if p_value is null or p_value not between 1 and 9 then raise exception 'Rəqəm düzgün deyil';end if;
     if p_value<>p.solution[i]then r.mistakes=r.mistakes+1;
      if r.mistakes>=3 then r.status='lost';end if;
     else r.board[i]=p_value;end if;
    end if;
    if r.board[i]<>0 then r.notes=jsonb_set(r.notes,array[p_cell::text],'[]'::jsonb);end if;
    if old is distinct from r.board or oldnotes is distinct from r.notes then
     r.history=r.history||jsonb_build_array(jsonb_build_object('board',old,'notes',oldnotes));if jsonb_array_length(r.history)>150 then r.history=r.history-0;end if;
    end if;
   end if;
   -- Only a complete server-owned solution may earn LUMI. Client reward/board fields are never trusted.
   if r.board=p.solution then
    r.status='won';r.finished_at=clock_timestamp();
    insert into lumi_sudoku.completions(user_id,puzzle_id,run_id)values(u,r.puzzle_id,r.id)on conflict do nothing;
    get diagnostics n=row_count;
    if n>0 then select greatest(0,10000-coalesce(sum(delta),0))::integer into n from public.point_ledger where user_id=u and delta>0 and source<>'admin' and created_at>=date_trunc('day',clock_timestamp() at time zone 'Asia/Baku') at time zone 'Asia/Baku';r.credited=least(r.reward,n);if r.credited>0 then perform public.apply_verified_points(u,r.credited,'sudoku','sudoku:'||r.id);select credited into r.credited from public.lumi_point_receipts where user_id=u and event_key='sudoku:'||r.id;end if;end if;
   end if;
   if r.status in('lost','won')then r.elapsed=r.elapsed+greatest(0,extract(epoch from clock_timestamp()-r.resumed_at)::integer);r.paused=true;end if;
  end if;
 end if;
 update lumi_sudoku.runs set board=r.board,notes=r.notes,mistakes=r.mistakes,hints=r.hints,history=r.history,status=r.status,paused=r.paused,elapsed=r.elapsed,resumed_at=r.resumed_at,finished_at=r.finished_at,credited=r.credited,revive_receipt=r.revive_receipt where id=r.id;
 insert into lumi_sudoku.events(user_id,request_id,run_id,kind,cell,value,receipt)values(u,p_request,p_id,p_kind,p_cell,p_value,p_receipt);
 return lumi_sudoku.packet(r.id);end;$function$;
CREATE OR REPLACE FUNCTION public.tiles_complete_direct(p_run uuid, p_level integer, p_checkpoint jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid=public.require_lumi_player();r public.tiles_runs%rowtype;p public.tiles_progress%rowtype;rules jsonb;cfg jsonb;v_score integer;steps integer;due integer;paid integer;today integer;v_board jsonb;elapsed numeric;
begin
 if p_run is null or p_checkpoint is null or jsonb_typeof(p_checkpoint)<>'object' or pg_column_size(p_checkpoint)>100000 or p_checkpoint->>'phase' is distinct from 'victory' or p_checkpoint->>'runId' is distinct from p_run::text or (p_checkpoint->>'level')::int is distinct from p_level then raise exception 'Invalid completed result';end if;
 insert into public.tiles_players(user_id)values(u)on conflict do nothing;
 perform 1 from public.tiles_players where user_id=u for update;
 select data into rules from public.tiles_rules where id;
 select config into cfg from public.tiles_levels where id=p_level;if not found then raise exception 'Level unavailable';end if;
 if p_level>1 and not exists(select 1 from public.tiles_progress where user_id=u and level_id=p_level-1 and completed)then raise exception 'Level locked';end if;
 select *into r from public.tiles_runs where id=p_run for update;
 if found and(r.user_id<>u or r.level_id<>p_level)then raise exception 'Run owner mismatch' using errcode='42501';end if;
 -- Keep the existing score-to-LUMI rules. No move/event replay or approval queue.
 v_score=least(greatest(0,coalesce((p_checkpoint->>'score')::int,0)),jsonb_array_length(cfg->'board')/2*20);
 v_board=p_checkpoint->'board';if jsonb_typeof(v_board) is distinct from 'array' then raise exception 'Missing board';end if;
 elapsed=greatest(0,coalesce((p_checkpoint->>'elapsed')::numeric,0));
 if r.id is null then
 insert into public.tiles_runs(id,user_id,level_id,board,helps)values(p_run,u,p_level,v_board,jsonb_build_object('hint',3,'shuffle',3,'undo',3))returning *into r;
 end if;
 insert into public.tiles_progress(user_id,level_id)values(u,p_level)on conflict do nothing;
 select *into p from public.tiles_progress where user_id=u and level_id=p_level for update;
 p.best_score=greatest(p.best_score,v_score);steps=p.best_score/(rules->>'score_step')::int;
 due=greatest(0,steps-p.rewarded_steps)*(rules->>'lumi_step')::int;
 select coalesce(sum(delta),0)::int into today from public.point_ledger where user_id=u and source='tiles' and created_at>=date_trunc('day',clock_timestamp() at time zone 'Asia/Baku')at time zone 'Asia/Baku';
 paid=least(due,greatest(0,(rules->>'daily_limit')::int-today));paid=paid/(rules->>'lumi_step')::int*(rules->>'lumi_step')::int;
 if paid>0 then perform public.apply_verified_points(u,paid,'tiles','tiles:'||p_level||':'||p.rewarded_steps||':'||(rules->>'lumi_step'));select credited into paid from public.lumi_point_receipts where user_id=u and event_key='tiles:'||p_level||':'||p.rewarded_steps||':'||(rules->>'lumi_step');p.rewarded_steps=p.rewarded_steps+ceil(paid::numeric/(rules->>'lumi_step')::int)::int;end if;
 update public.tiles_progress set best_score=p.best_score,rewarded_steps=p.rewarded_steps,completed=true,stars=greatest(stars,case when elapsed<=90+ceil(p_level/20.0)*30 then 3 when elapsed<=(90+ceil(p_level/20.0)*30)*1.6 then 2 else 1 end)where user_id=u and level_id=p_level;
 update public.tiles_runs set board=v_board,checkpoint=p_checkpoint,score=v_score,reward_paid=reward_paid+paid where id=p_run;
 return jsonb_build_object('state',public.tiles_state(),'credited',paid,'run_earned',r.reward_paid+paid,'pending',due-paid,'reward_status',case when paid>0 or r.reward_paid>0 then 'credited'when due>0 then 'daily_limit'else 'already_rewarded'end);
end;$function$;
CREATE OR REPLACE FUNCTION public.lumi_rewarded_claim(p_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid=public.require_lumi_player();r public.lumi_admob_requests%rowtype;begin
 select * into r from public.lumi_admob_requests where id=p_id and user_id=u;if not found then raise exception 'Reward not found';end if;
 return jsonb_build_object('credited',case when r.placement='lumi_bonus' then coalesce((select credited from public.lumi_point_receipts where user_id=u and event_key='ad-lumi:'||r.id),0)else r.amount end,'id',r.id,'status',case when r.status='pending'and r.created_at<clock_timestamp()-interval '30 minutes'then 'expired'else r.status end,'placement',r.placement,'state',public.lumi_platform_state());
end;$function$;
CREATE OR REPLACE FUNCTION public.lumi_admin_competition(p_action text DEFAULT 'overview'::text, p_data jsonb DEFAULT '{}'::jsonb, p_request uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare cfg public.lumi_control_settings%rowtype;s public.lumi_competition_schedule%rowtype;r public.lumi_rounds%rowtype;
 prior public.lumi_admin_requests%rowtype;result jsonb;old jsonb;a timestamptz;b timestamptz;reason text;en boolean;roundid uuid;
begin
 if not public.is_lumi_admin()then raise exception 'Admin access required'using errcode='42501';end if;
 select *into cfg from public.lumi_control_settings where id for update;
 perform pg_advisory_xact_lock(4973678982999079);
 select *into s from public.lumi_competition_schedule where id for update;
 if p_action<>'overview'then
  if p_request is null then raise exception 'Request id required';end if;
  reason=trim(coalesce(p_data->>'reason',''));if length(reason)not between 3 and 500 then raise exception 'Reason required';end if;
  select *into prior from public.lumi_admin_requests where request_id=p_request;
  if found then
   if prior.actor_id<>auth.uid()or prior.operation<>'competition.'||p_action or prior.payload<>p_data then raise exception 'Request conflict';end if;
   return prior.result;
  end if;
  old=to_jsonb(s)||jsonb_build_object('enabled',cfg.data->'competition_enabled');
  if p_action='start_now'then
if coalesce((p_data->>'duration_days')::integer,7)not between 1 and 60 then raise exception 'Invalid duration';end if;
for r in select *from public.lumi_rounds where status='active'and finalized_at is null for update loop update public.lumi_rounds set ends_at=clock_timestamp()where id=r.id;perform public.lumi_finalize_round(r.id);end loop;
update public.lumi_competition_schedule set starts_at=clock_timestamp(),ends_at=clock_timestamp()+make_interval(days=>coalesce((p_data->>'duration_days')::integer,7)),version=version+1,updated_at=clock_timestamp()where id;en=true;
elsif p_action='toggle'then
   if jsonb_typeof(p_data->'enabled')is distinct from 'boolean'then raise exception 'Enabled must be boolean';end if;
   en=(p_data->>'enabled')::boolean;
   update public.lumi_competition_schedule set version=version+1,updated_at=clock_timestamp()where id;
  elsif p_action='save'then
   if(p_data->>'version')::integer is distinct from s.version then raise exception 'Schedule changed; reload';end if;
   a=(p_data->>'starts_at')::timestamptz;b=(p_data->>'ends_at')::timestamptz;
   if a is null or b is null or b<=clock_timestamp()or b-a<interval '1 hour'or b-a>interval '60 days' then raise exception 'Invalid campaign dates';end if;
   if jsonb_typeof(p_data->'enabled')is distinct from 'boolean'or jsonb_typeof(p_data->'auto_repeat')is distinct from 'boolean'then raise exception 'Boolean required';end if;
   if nullif(trim(p_data->>'title'),'')is null then raise exception 'Title required';end if;
   roundid=nullif(p_data->>'round_id','')::uuid;
   if roundid is not null then
    select *into r from public.lumi_rounds where id=roundid and status='active'and finalized_at is null for update;
    if not found then raise exception 'Campaign already finished';end if;
    if a<>r.starts_at and exists(select 1 from public.lumi_week_scores where round_id=r.id and points>0)then raise exception 'Cannot move start after points were earned';end if;
   else
    if a<clock_timestamp()-interval '1 minute'then raise exception 'New campaign must start in the future';end if;
    if exists(select 1 from public.lumi_rounds where selection_mode='top3'and prize_enabled and ends_at+make_interval(days=>(p_data->>'gap_days')::integer)>a)then raise exception 'Allow the configured break after the current campaign';end if;
   end if;
   if exists(select 1 from public.lumi_rounds where status='active'and id is distinct from roundid and starts_at<b and ends_at>a)then raise exception 'Campaign dates overlap';end if;
   update public.lumi_competition_schedule set title=left(trim(p_data->>'title'),100),starts_at=a,ends_at=b,
    gap_days=(p_data->>'gap_days')::integer,auto_repeat=(p_data->>'auto_repeat')::boolean,version=version+1,updated_at=clock_timestamp()where id;
   if roundid is not null then update public.lumi_rounds set title=left(trim(p_data->>'title'),100),starts_at=a,ends_at=b where id=roundid;end if;
   en=(p_data->>'enabled')::boolean;
  else raise exception 'Unknown campaign action';end if;
  update public.lumi_control_settings set data=jsonb_set(data,'{competition_enabled}',to_jsonb(en)),version=version+1 where id;
  if en then update public.lumi_rounds set prize_enabled=true where status='active'and finalized_at is null and ends_at>clock_timestamp();end if;
 end if;
 perform public.lumi_current_round();
 select *into s from public.lumi_competition_schedule where id;
 select *into r from public.lumi_rounds where status='active'and finalized_at is null order by starts_at desc limit 1;
 result=jsonb_build_object('schedule',to_jsonb(s),'enabled',(select data->'competition_enabled' from public.lumi_control_settings where id),'round',case when r.id is null then null else to_jsonb(r)end);
 if p_action<>'overview'then
  insert into public.admin_audit(actor_id,action,target_id,before_data,after_data,reason)values(auth.uid(),'competition.'||p_action,'global',old,result,reason);
  insert into public.lumi_admin_requests(request_id,actor_id,operation,payload,result)values(p_request,auth.uid(),'competition.'||p_action,p_data,result);
 end if;return result;
end;$function$;

CREATE OR REPLACE FUNCTION public.puzzle_2048_move(p_id uuid, p_revision integer, p_request uuid, p_direction text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid=public.require_lumi_player();s public.puzzle_2048_sessions%rowtype;b integer[];idx integer[];vals integer[];outvals integer[];n integer;k integer;i integer;a integer;v integer;gain integer=0;bonus integer=0;emptycells integer[];possible boolean=false;t timestamptz;
begin
if p_request is null or p_direction is null or p_direction not in('left','right','up','down') then raise exception 'Invalid move';end if;
perform 1 from public.wallets where user_id=u for update;
select * into s from public.puzzle_2048_sessions where user_id=u for update;
if not found then raise exception 'Start game first';end if;
if s.id is distinct from p_id or s.revision is distinct from p_revision or s.last_request=p_request or s.over then return public.puzzle_2048_state();end if;
if not exists(select 1 from public.app_settings where key='games' and (value->>'2048')::boolean) or exists(select 1 from public.app_settings where key='general' and (value->>'maintenance')::boolean) then raise exception 'Game disabled';end if;
t=clock_timestamp();if s.last_move_at is not null and t-s.last_move_at<interval '150 milliseconds' then raise exception 'Move too fast';end if;
b=s.board;
for n in 0..3 loop
idx='{}';vals='{}';outvals='{}';
for k in 0..3 loop i=case p_direction when 'left' then n*4+k+1 when 'right' then n*4+4-k when 'up' then k*4+n+1 else (3-k)*4+n+1 end;idx=array_append(idx,i);if b[i]>0 then vals=array_append(vals,b[i]);end if;end loop;
k=1;while k<=coalesce(array_length(vals,1),0) loop
v=vals[k];if k<array_length(vals,1) and vals[k]=vals[k+1] and v<1073741824 then v=v*2;gain=gain+v;if v>=16 then bonus=bonus+(log(2,v::numeric)::integer-3)*public.lumi_rule('puzzle_multiplier',1);end if;k=k+1;end if;outvals=array_append(outvals,v);k=k+1;end loop;
for k in 1..4 loop b[idx[k]]=coalesce(outvals[k],0);end loop;end loop;
if b=s.board then return public.puzzle_2048_state();end if;
emptycells='{}';for i in 1..16 loop if b[i]=0 then emptycells=array_append(emptycells,i);end if;end loop;
if array_length(emptycells,1)>0 then i=emptycells[1+floor(random()*array_length(emptycells,1))::integer];b[i]=case when random()<0.97 then 2 else 4 end;end if;
for i in 1..16 loop if b[i]=0 or (i%4<>0 and b[i]=b[i+1]) or (i<=12 and b[i]=b[i+4]) then possible=true;end if;end loop;
if bonus>0 then perform public.apply_verified_points(u,bonus,'2048','2048:'||s.id::text||':'||(s.revision+1)::text);select credited into bonus from public.lumi_point_receipts where user_id=u and event_key='2048:'||s.id::text||':'||(s.revision+1)::text;end if;
update public.puzzle_2048_sessions set board=b,score=score+gain,earned=earned+bonus,best=greatest(best,score+gain),over=not possible,revision=revision+1,last_request=p_request,last_move_at=t where user_id=u;
return public.puzzle_2048_state();end;$function$;

CREATE OR REPLACE FUNCTION public.tiles_bonus_claim(p_kind text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid=public.require_lumi_player();d date=(clock_timestamp()at time zone 'Asia/Baku')::date;s jsonb;t jsonb;n integer;period_day date=d;inserted integer;begin
 perform public.lumi_rate_guard('tiles-bonus',30,60);perform 1 from public.wallets where user_id=u for update;
 s=public.tiles_bonus_state();
 if p_kind='daily'then n=((s->'daily'->>'day')::integer)*25;
 else select value into t from jsonb_array_elements(s->'tasks')where value->>'id'=p_kind;if t is null then raise exception 'Unknown task';end if;if(t->>'progress')::integer<(t->>'target')::integer then raise exception 'Task incomplete';end if;n=(t->>'reward')::integer;if p_kind='week10'then period_day=(public.lumi_week_start()at time zone 'Asia/Baku')::date;end if;end if;
 insert into public.tiles_bonus_claims(user_id,kind,period,amount)values(u,p_kind,period_day,n)on conflict do nothing;get diagnostics inserted=row_count;
 if inserted=1 then perform public.apply_verified_points(u,n,'tiles_bonus','tiles-bonus:'||p_kind||':'||period_day);select credited into n from public.lumi_point_receipts where user_id=u and event_key='tiles-bonus:'||p_kind||':'||period_day;update public.tiles_bonus_claims set amount=n where user_id=u and kind=p_kind and period=period_day;else n=0;end if;
 return jsonb_build_object('credited',n,'state',public.tiles_bonus_state());end;$function$;

CREATE OR REPLACE FUNCTION public.tiles_sync(p_run uuid, p_level integer, p_events jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid=public.require_lumi_player();r public.tiles_runs%rowtype;p public.tiles_progress%rowtype;rules jsonb;cfg jsonb;e jsonb;a jsonb;b jsonb;nb jsonb;h jsonb;key text;kind text;stock text;i integer;n integer;used integer;steps integer;due integer;paid integer=0;today integer;initial integer;affected integer;bal bigint;
begin
 if p_run is null or jsonb_typeof(p_events)<>'array' or jsonb_array_length(p_events)>2000 then raise exception 'Invalid events';end if;
 insert into public.tiles_players(user_id) values(u) on conflict do nothing;
 perform 1 from public.tiles_players where user_id=u for update;
 select data into rules from public.tiles_rules where id;initial=(rules->>'initial_helps')::int;
 select config into cfg from public.tiles_levels where id=p_level;if not found then raise exception 'Level unavailable';end if;
 if p_level>1 and not exists(select 1 from public.tiles_progress where user_id=u and level_id=p_level-1 and completed) then raise exception 'Level locked';end if;
 select * into r from public.tiles_runs where id=p_run for update;
 if found then if r.user_id<>u or r.level_id<>p_level then raise exception 'Run owner mismatch' using errcode='42501';end if;
 else
  insert into public.tiles_runs(id,user_id,level_id,board,helps) values(p_run,u,p_level,cfg->'board',jsonb_build_object('hint',initial,'shuffle',initial,'undo',initial)) returning * into r;
 end if;
 n=jsonb_array_length(r.events);
 if jsonb_array_length(p_events)<n then
  if (select coalesce(jsonb_agg(v order by ord),'[]') from jsonb_array_elements(r.events) with ordinality x(v,ord) where ord<=jsonb_array_length(p_events))<>p_events then raise exception 'Event conflict';end if;
  return jsonb_build_object('state',public.tiles_state(),'credited',0,'sequence',n);
 end if;
 if (select coalesce(jsonb_agg(v order by ord),'[]') from jsonb_array_elements(p_events) with ordinality x(v,ord) where ord<=n)<>r.events then raise exception 'Event conflict';end if;
 for i in n..jsonb_array_length(p_events)-1 loop
  e=p_events->i;kind=e->>'type';
  if kind='match' then
   select t into a from jsonb_array_elements(r.board)t where (t->>'id')::int=(e->'ids'->>0)::int;
   select t into b from jsonb_array_elements(r.board)t where (t->>'id')::int=(e->'ids'->>1)::int;
   if a is null or b is null or a->>'id'=b->>'id' or a->>'symbol'<>b->>'symbol' or not public.tiles_free(r.board,a) or not public.tiles_free(r.board,b) then raise exception 'Invalid match';end if;
   r.history=r.history||jsonb_build_array(jsonb_build_object('board',r.board,'score',r.score));
   select jsonb_agg(case when t->>'id' in(a->>'id',b->>'id') then t||'{"removed":true}'::jsonb else t end order by ord) into r.board from jsonb_array_elements(r.board) with ordinality x(t,ord);r.score=r.score+20;
  elsif kind in('hint','shuffle','undo') then
   used=(r.helps->>kind)::int;
   if used<=0 then
    stock=case kind when 'hint' then 'hints' when 'shuffle' then 'shuffles' else 'undos' end;
    execute format('update public.tiles_players set %I=%I-1 where user_id=$1 and %I>0',stock,stock,stock) using u;
    get diagnostics affected=row_count;if affected=0 then raise exception 'No helper remaining';end if;
   else r.helps=jsonb_set(r.helps,array[kind],to_jsonb(used-1));end if;
   if kind='hint' then
    if not exists(select 1 from jsonb_array_elements(r.board)a cross join jsonb_array_elements(r.board)b where a->>'id'<>b->>'id' and a->>'symbol'=b->>'symbol' and public.tiles_free(r.board,a) and public.tiles_free(r.board,b)) then raise exception 'No hint available';end if;
   elsif kind='undo' then
    if jsonb_array_length(r.history)=0 then raise exception 'Nothing to undo';end if;h=r.history->-1;r.board=h->'board';r.score=(h->>'score')::int;r.history=r.history-(jsonb_array_length(r.history)-1);
   else
    nb=e->'board';
    if jsonb_typeof(nb)<>'array' or jsonb_array_length(nb)<>jsonb_array_length(r.board) then raise exception 'Invalid shuffle';end if;
    if exists(select 1 from jsonb_array_elements(r.board) with ordinality x(t,ord) where (t-'symbol') is distinct from ((nb->(ord::int-1))-'symbol') or ((t->>'removed')::boolean and t<>nb->(ord::int-1))) then raise exception 'Shuffle geometry changed';end if;
    if (select jsonb_agg(s order by s) from jsonb_array_elements(r.board)t cross join lateral (select t->>'symbol' s)q where not(t->>'removed')::boolean) is distinct from (select jsonb_agg(s order by s) from jsonb_array_elements(nb)t cross join lateral (select t->>'symbol' s)q where not(t->>'removed')::boolean) then raise exception 'Shuffle symbols changed';end if;
    r.history=r.history||jsonb_build_array(jsonb_build_object('board',r.board,'score',r.score));r.board=nb;
   end if;
  elsif kind='rewarded_help'then
 if not exists(select 1 from public.lumi_admob_requests where id=(e->>'receiptId')::uuid and user_id=u and placement=case e->>'help' when 'hint'then 'tiles_hint' when 'undo'then 'tiles_undo' when 'shuffle'then 'tiles_shuffle' else ''end and context_id=p_run and status='verified')then raise exception 'Verified shuffle required';end if;
 update public.lumi_admob_requests set status='consumed'where id=(e->>'receiptId')::uuid;
 r.helps=jsonb_set(r.helps,array[e->>'help'],to_jsonb((r.helps->>(e->>'help'))::int+1));
 else raise exception 'Unsupported event';end if;
  r.events=r.events||jsonb_build_array(e);
 end loop;
 insert into public.tiles_progress(user_id,level_id)values(u,p_level)on conflict do nothing;
 select * into p from public.tiles_progress where user_id=u and level_id=p_level for update;
 p.best_score=greatest(p.best_score,r.score);steps=p.best_score/(rules->>'score_step')::int;due=greatest(0,steps-p.rewarded_steps)*(rules->>'lumi_step')::int;
 select coalesce(sum(delta),0)::int into today from public.point_ledger where user_id=u and source='tiles' and created_at>=date_trunc('day',clock_timestamp() at time zone 'Asia/Baku') at time zone 'Asia/Baku';
 paid=least(due,greatest(0,(rules->>'daily_limit')::int-today));paid=paid/(rules->>'lumi_step')::int*(rules->>'lumi_step')::int;
 if exists(select 1 from jsonb_array_elements(r.board)t where not(t->>'removed')::boolean)then paid=0;end if;if paid>0 then bal=public.apply_verified_points(u,paid,'tiles','tiles:'||p_level||':'||p.rewarded_steps||':'||(rules->>'lumi_step'));select credited into paid from public.lumi_point_receipts where user_id=u and event_key='tiles:'||p_level||':'||p.rewarded_steps||':'||(rules->>'lumi_step');p.rewarded_steps=p.rewarded_steps+ceil(paid::numeric/(rules->>'lumi_step')::int)::int;end if;
 update public.tiles_progress set best_score=p.best_score,rewarded_steps=p.rewarded_steps,completed=completed or not exists(select 1 from jsonb_array_elements(r.board)t where not(t->>'removed')::boolean) where user_id=u and level_id=p_level;
 update public.tiles_runs set board=r.board,history=r.history,events=r.events,score=r.score,helps=r.helps,reward_paid=reward_paid+paid where id=p_run;
 return jsonb_build_object('state',public.tiles_state(),'credited',paid,'run_earned',(select reward_paid from public.tiles_runs where id=p_run),'sequence',jsonb_array_length(r.events),'pending',due-paid,'reward_status',case when exists(select 1 from jsonb_array_elements(r.board)t where not(t->>'removed')::boolean)then 'incomplete'when paid>0 or(select reward_paid from public.tiles_runs where id=p_run)>0 then 'credited'when due>0 then 'daily_limit'else 'already_rewarded'end);
end;$function$;
update public.eyo_config set data=jsonb_set(data,'{daily_limit}','5500'),version=version+1 where id;
update public.tiles_rules set data=jsonb_set(data,'{daily_limit}','5500'),version=version+1 where id;

CREATE OR REPLACE FUNCTION public.lumi_push_claim()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$declare batch jsonb;begin
 perform pg_advisory_xact_lock(hashtext('lumi-push-fanout'));
 insert into public.lumi_push_deliveries(queue_id,device_id)
 select q.id,d.id from public.lumi_push_queue q join public.lumi_push_devices d on d.user_id=q.user_id and d.enabled
 join public.lumi_notification_preferences p on p.user_id=q.user_id and p.push_enabled
 join public.user_profiles u on u.id=q.user_id and not u.is_suspended and not u.deletion_pending
 where q.notification_id is not null and q.created_at>clock_timestamp()-interval '1 hour' and q.created_at>=d.last_seen-interval '5 minutes'
 and case q.kind when 'hourly'then p.hourly when 'daily'then p.daily when 'ranking'then p.ranking else true end
 on conflict do nothing;
 update public.lumi_push_deliveries x set status='expired'from public.lumi_push_queue q where x.queue_id=q.id and x.status in('pending','retry','sending')and(q.created_at<clock_timestamp()-interval '1 hour' or x.attempts>=5);
 with due as(select x.id from public.lumi_push_deliveries x join public.lumi_push_devices d on d.id=x.device_id and d.enabled join public.lumi_push_queue q on q.id=x.queue_id and q.user_id=d.user_id join public.lumi_notification_preferences p on p.user_id=d.user_id and p.push_enabled where (x.status in('pending','retry')and x.next_at<=clock_timestamp()or x.status='sending'and x.locked_at<clock_timestamp()-interval '3 minutes')and case q.kind when 'hourly'then p.hourly when 'daily'then p.daily when 'ranking'then p.ranking else true end order by case when q.kind in('ranking','winner')then 0 when q.kind='hourly'then 2 else 1 end,x.id limit 40 for update of x skip locked),claimed as(update public.lumi_push_deliveries x set status='sending',attempts=attempts+1,locked_at=clock_timestamp()from due where x.id=due.id returning x.*)
 select coalesce(jsonb_agg(jsonb_build_object('id',c.id,'attempt',c.attempts,'token',d.token,'platform',d.platform,'title',q.title,'body',q.body,'route',q.route,'kind',q.kind,'notification_id',q.notification_id)),'[]'::jsonb)into batch from claimed c join public.lumi_push_devices d on d.id=c.device_id join public.lumi_push_queue q on q.id=c.queue_id;return batch;end;$function$;

CREATE OR REPLACE FUNCTION public.lumi_blast_progress(p_user uuid, p_level integer DEFAULT NULL::integer, p_stars integer DEFAULT NULL::integer, p_score integer DEFAULT NULL::integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  awarded integer := 0;
  loaded jsonb;
  highest integer;
begin
  perform 1 from public.user_profiles where id=p_user and not is_suspended for update;
  if not found then raise exception 'Player unavailable'; end if;

  if p_level is not null then
    if p_level not between 1 and 180 or p_stars is null or p_stars not between 1 and 3
       or p_score is null or p_score not between 1 and 2000000 then
      raise exception 'Invalid completion';
    end if;
    if p_level>1 and not exists (
      select 1 from lumi_blast.completions where user_id=p_user and level=p_level-1
    ) then raise exception 'Level locked'; end if;

    insert into lumi_blast.completions(user_id,level,stars,best_score)
    values(p_user,p_level,p_stars,p_score) on conflict (user_id,level) do nothing;
    if found then
      awarded := 30+5*((p_level-1)/30);
      perform public.apply_verified_points(p_user,awarded,'lumi_blast','lumi_blast:level:'||p_level); select credited into awarded from public.lumi_point_receipts where user_id=p_user and event_key='lumi_blast:level:'||p_level;
    else
      update lumi_blast.completions set stars=greatest(stars,p_stars),best_score=greatest(best_score,p_score)
      where user_id=p_user and level=p_level;
    end if;
  end if;

  select coalesce(jsonb_object_agg(level,stars),'{}'::jsonb),coalesce(max(level),0)
    into loaded,highest from lumi_blast.completions where user_id=p_user;
  return jsonb_build_object('stars',loaded,'unlocked',least(180,highest+1),'credited',awarded);
end;
$function$;
