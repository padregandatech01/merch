-- Synthetic scenario, rollback by default; never run as a production seed.
begin;
do $test$
declare relation_id uuid; supplier uuid:=gen_random_uuid(); maker uuid:=gen_random_uuid(); checker uuid:=gen_random_uuid(); app uuid:=gen_random_uuid(); qual uuid:=gen_random_uuid(); item uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); prev uuid:=gen_random_uuid(); next_id uuid:=gen_random_uuid(); d uuid:=gen_random_uuid(); nd uuid:=gen_random_uuid(); stamp timestamptz; k text:='demo-merch-'||gen_random_uuid()::text; day date:=(now() at time zone 'Asia/Manila')::date; terms jsonb; next_terms jsonb; old_end timestamptz; result jsonb; other uuid:=gen_random_uuid(); paid_at timestamptz:=now(); buyer uuid:=gen_random_uuid(); rate uuid:=gen_random_uuid(); quote uuid:=gen_random_uuid(); ord uuid:=gen_random_uuid(); line uuid:=gen_random_uuid(); alloc uuid:=gen_random_uuid(); proposal uuid; refunded_at_value timestamptz; req uuid; listing uuid:=gen_random_uuid(); at_time timestamptz:=now()-interval '2 hours';
begin
 if current_setting('loxada.demo.persist',true)='on' then
  select id into strict buyer from auth.users where email='demo-merch-customer@example.invalid' and email_confirmed_at is not null and raw_app_meta_data->>'loxada_demo'='true';
 else
  insert into auth.users(id,email,email_confirmed_at,raw_user_meta_data,raw_app_meta_data) values(buyer,k||'customer@example.invalid',now(),'{}','{}');
 end if;
 if current_setting('loxada.demo.persist',true)='on' then
  select id into strict maker from auth.users where email='demo-merch-admin@example.invalid' and email_confirmed_at is not null and raw_app_meta_data->>'loxada_demo'='true';
 else
  insert into auth.users(id,email,email_confirmed_at,raw_user_meta_data,raw_app_meta_data) values(maker,k||'admin@example.invalid',now(),'{}','{}');
 end if;
 if current_setting('loxada.demo.persist',true)='on' then
  select id into strict checker from auth.users where email='demo-merch-finance@example.invalid' and email_confirmed_at is not null and raw_app_meta_data->>'loxada_demo'='true';
 else
  insert into auth.users(id,email,email_confirmed_at,raw_user_meta_data,raw_app_meta_data) values(checker,k||'finance@example.invalid',now(),'{}','{}');
 end if;
 if current_setting('loxada.demo.persist',true)='on' then
  select id into strict supplier from auth.users where email='demo-merch-supplier@example.invalid' and email_confirmed_at is not null and raw_app_meta_data->>'loxada_demo'='true';
 else
  insert into auth.users(id,email,email_confirmed_at,raw_user_meta_data,raw_app_meta_data) values(supplier,k||'supplier@example.invalid',now(),'{}','{}');
 end if;
 insert into public.staff_roles(user_id,role) values(maker,'dept_admin'),(checker,'dept_admin');
 insert into public.portal_accounts(user_id,account_type,display_name,status) values(supplier,'wholesaler','[DEMO] Harbor participant','active') on conflict(user_id) do update set account_type='wholesaler',status='active';
 insert into public.supplier_relationships(user_id,supplier_type,invited_email,status) values(supplier,'wholesaler',(select email from auth.users where id=supplier),'completed');
 insert into public.supplier_applications(id,user_id,legal_name,contact_email,capability_statement,affirmed,status,reviewed_at) values(app,supplier,'[DEMO] Harbor participant',k||'s@example.invalid','Synthetic demo supplier; not a real commercial contract',true,'verified',now()) returning updated_at into stamp;
 insert into supply_work.qualifications(id,application_id,owner_id,supplier_role,application_revision,reviewer_id,evidence_ref,assessment) values(qual,app,supplier,'wholesaler',stamp,checker,'test evidence','Rollback qualification');
 insert into supply_work.items(id,owner_id,application_id,supplier_role,head,external_key) values(item,supplier,app,'wholesaler',1,k);
 terms:=jsonb_build_object('namespace',k,'external_id','title1','season','s1','episodes','e1','language','Japanese','territories','PH','platform','Web','valid_from',(day-60)::text,'valid_until',(day+10)::text,'price_centavos',500,'manifest','episode','authority_claim','test');
 insert into supply_work.revisions(item_id,revision,state,title,fields,application_revision,qualification_id) values(item,1,'submitted','[DEMO] Harbor Tales — Illustrated Keychain',terms,stamp,qual);
 insert into commercial_work.budget(id,related_ref,label,ceiling,owner_evidence,valid_until) values(b,k,'[DEMO] Harbor procurement budget',100000,'test',now()+interval '30 days');
 insert into commercial_work.request(id,item_id,revision,stage,budget_id,amount,quantity,exclusive,scope,requested_by,expires_at) values(prev,item,1,'wholesale',b,60000,120,false,'test',maker,now()+interval '2 days');
 insert into commercial_work.review(request_id,kind,actor,evidence) values(prev,'routine',checker,'test prior approval');
 insert into commercial_work.contract(request_id,contract_ref,notice_ref,recorded_by) values(prev,k,'test',maker);
 insert into commercial_work.delivery(id,request_id,subject_ref,quantity,delivery_ref,submitted_by) values(d,prev,k,120,k,supplier);
 insert into commercial_work.acceptance(delivery_id,accepted_units,payable,acceptance_ref,invoice_ref,actor) values(d,120,60000,k,k,checker);


 insert into public.portal_accounts(user_id,account_type,display_name,status) values(buyer,'buyer','[DEMO] Harbor participant','active') on conflict(user_id) do update set account_type='buyer',status='active';
 insert into merch_stock.lots(lot_id,sku,warehouse,acquisition,contract_ref,inspection_line_ref,ownership_ref,eligibility_ref,accepted,quarantined,accepted_at) values(k,k,k,'wholesale',k,k,k,k,120,0,((date_trunc('month',now() at time zone 'Asia/Manila')::date-interval '6 months')::date-interval '7 days') at time zone 'Asia/Manila');
 insert into merch_orders.shipping_rates(id,postal_code,municipality,warehouse,carrier,provider,approval_ref,fee_centavos,max_units,valid_from,valid_until) values(rate,'5800','Test',k,'test','paymongo',k,100,10,((date_trunc('month',now() at time zone 'Asia/Manila')::date-interval '6 months')::date-interval '7 days') at time zone 'Asia/Manila',now()+interval '1 day');
 insert into merch_orders.quotes(id,buyer,cart_revision,rate,warehouse,carrier,provider,fee,amount,expires_at,terms) values(quote,buyer,1,rate,k,'test','paymongo',100,2100,at_time+interval '15 minutes','{}');
 insert into merch_orders.orders(id,quote_id,buyer,created_at,expires_at,state,provider,warehouse,carrier,amount,fee,payment_ref,paid_at) values(ord,quote,buyer,at_time,at_time+interval '15 minutes','paid','paymongo',k,'test',2100,100,k,at_time);
 insert into merch_orders.order_lines(id,order_id,listing_id,sku,title,quantity,price,net_price) values(line,ord,listing,k,'[DEMO] Harbor Tales — Illustrated Keychain',2,1000,1000);
 insert into merch_orders.allocations(id,line_id,lot_id,units,unit_cost,state) values(alloc,line,k,2,500,'paid');

 insert into merch_orders.payment_events values('paymongo',k,k,ord,2100,'PHP',at_time,'paid');
 insert into merch_orders.fulfillments(event_ref,allocation_id,kind,units,occurred_at,evidence_ref,tracking_ref) values(k||'dispatch',alloc,'dispatch',2,at_time+interval '1 minute',k,k);
 insert into merch_orders.fulfillments(event_ref,allocation_id,kind,units,occurred_at,evidence_ref,parent_ref) values(k||'delivery',alloc,'delivery',2,at_time+interval '2 minutes',k,k||'dispatch');
 perform set_config('request.jwt.claim.sub',buyer::text,true);
 begin perform public.merch_bi_finance_cube();raise exception 'CUBE TEST FAIL customer access';exception when insufficient_privilege then null;end;
 req:=public.merch_request_remedy(line,'return',1,'change_of_mind');
 update merch_orders.requests set requested_at=at_time+interval '3 minutes' where id=req;
 begin perform public.merch_support_workspace('open',1);raise exception 'TEST FAIL buyer queue';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claim.sub',maker::text,true);
 insert into commercial_work.delegation(user_id,scope,authority_ref,valid_from,valid_until) values(maker,'payment','test',now()-interval '1 day',now()+interval '1 day'),(maker,'finance','test',now()-interval '1 day',now()+interval '1 day'),(checker,'finance','test',now()-interval '1 day',now()+interval '1 day');
 begin perform public.merch_propose_return_refund(req,'no inspection');raise exception 'TEST FAIL premature review';exception when others then if sqlerrm like 'TEST FAIL%' then raise;end if;end;
 insert into merch_orders.fulfillments(event_ref,allocation_id,kind,units,occurred_at,evidence_ref,parent_ref) values(k||'inspection',alloc,'return_inspected',1,at_time+interval '4 minutes','test inspection',k||'delivery');
 result:=public.merch_support_workspace('open',1);
 if not exists(select 1 from jsonb_array_elements(result->'rows') z where z->>'id'=req::text and z->'return_review'->>'status'='eligible' and z->'return_review'->>'amount'='1000') then raise exception 'Eligible return missing %',result;end if;
 begin perform public.merch_close_remedy(req,'resolved',clock_timestamp(),'arbitrary');raise exception 'TEST FAIL premature closure';exception when others then if sqlerrm like 'TEST FAIL%' then raise;end if;end;
 begin perform public.merch_confirm_refund(k||'refund',ord,k,line,1,1000,clock_timestamp(),'arbitrary',k||'provider');raise exception 'TEST FAIL unapproved confirmation';exception when others then if sqlerrm like 'TEST FAIL%' then raise;end if;end;
 proposal:=public.merch_propose_return_refund(req,'test inspected unused goods');
 begin perform public.merch_review_return_refund(proposal,true,'self review');raise exception 'TEST FAIL self review';exception when others then if sqlerrm like 'TEST FAIL%' then raise;end if;end;
 perform set_config('request.jwt.claim.sub',checker::text,true);
 perform public.merch_review_return_refund(proposal,true,'test independent finance');
 if (select state from merch_orders.requests where id=req)<>'open' or exists(select 1 from merch_orders.cash_refunds where order_id=ord) then raise exception 'Approval changed request or cash ledger prematurely';end if;
 begin perform public.merch_confirm_refund(k||'refund',ord,k,line,1,1100,clock_timestamp(),'routine-return:'||proposal::text,k||'provider');raise exception 'TEST FAIL shipping included';exception when others then if sqlerrm like 'TEST FAIL%' then raise;end if;end;
 refunded_at_value:=clock_timestamp();
 perform public.merch_confirm_refund(k||'refund',ord,k,line,1,1000,refunded_at_value,'routine-return:'||proposal::text,k||'provider');
 perform public.merch_confirm_refund(k||'refund',ord,k,line,1,1000,refunded_at_value,'routine-return:'||proposal::text,k||'provider');
 if (select count(*) from merch_orders.cash_refunds where order_id=ord)<>1 or (select state from merch_orders.requests where id=req)<>'resolved' or not exists(select 1 from merch_orders.return_refund_receipt where proposal_id=proposal and refund_ref=k||'refund') then raise exception 'Confirmed receipt not linked';end if;
 if exists(select 1 from merch_orders.fulfillments where allocation_id=alloc and kind='return_restock') then raise exception 'Refund generated unauthorized restock';end if;
 result:=public.merch_support_workspace('history',1);
 if not exists(select 1 from jsonb_array_elements(result->'rows') z where z->>'id'=req::text and z->'return_review'->>'status'='confirmed' and z->'return_review'->>'refund_ref'=k||'refund') then raise exception 'History evidence missing';end if;
 select id into strict relation_id from public.supplier_relationships where user_id=supplier;
 insert into public.supplier_messages(relationship_id,sender_user_id,sender_kind,body,created_at) values
 (relation_id,maker,'admin','[DEMO] Thank you for your interest in the Harbor Tales collection. Please send the item quotation and inspection details.',clock_timestamp()-interval '3 minutes'),
 (relation_id,supplier,'supplier','[DEMO] I have submitted the wholesale quotation. Could you confirm the requirements before we proceed?',clock_timestamp()-interval '2 minutes'),
 (relation_id,maker,'admin','[DEMO] Received. We will review the submitted evidence and confirm the next step.',clock_timestamp()-interval '1 minute');
 if (select count(*) from public.supplier_messages where relationship_id=relation_id)<>3 then raise exception 'Demo thread is not linked';end if;
 if not exists(select 1 from public.supplier_relationships where id=relation_id and user_id=supplier and last_sender_kind='admin' and last_message_at is not null) then raise exception 'Demo inbox metadata missing';end if;
 -- History uses actual source records; no precomputed dashboard values.
 declare base_month date:=(date_trunc('month',now() at time zone 'Asia/Manila')::date-interval '6 months')::date; month_key date; closed_day date; start_at timestamptz; until_at timestamptz; previous_end timestamptz[]:=array_fill(null::timestamptz,array[15]); people uuid[]:=array[]::uuid[]; person uuid; j integer; i integer; ref text; packet jsonb; hist_order uuid; hist_quote uuid; hist_line uuid; hist_alloc uuid; hist_period uuid; hist_vol uuid; hist_edition uuid; 
 begin
 for j in 1..15 loop
  person:=gen_random_uuid();
  if current_setting('loxada.demo.persist',true)='on' then
   select id into strict person from auth.users where email='demo-merch-history-'||lpad(j::text,2,'0')||'@example.invalid' and email_confirmed_at is not null and raw_app_meta_data->>'loxada_demo'='true';
  else
   insert into auth.users(id,email,email_confirmed_at,raw_user_meta_data,raw_app_meta_data) values(person,k||'-history-'||j||'@example.invalid',now(),'{}','{}');
  end if;
  insert into public.portal_accounts(user_id,account_type,display_name,status) values(person,'buyer','[DEMO] Harbor customer '||lpad(j::text,2,'0'),'active') on conflict(user_id) do update set account_type='buyer',display_name=excluded.display_name,status='active';
  people:=array_append(people,person);
 end loop;
 for i in 0..5 loop
  month_key:=(base_month+make_interval(months=>i))::date;
  start_at:=(month_key+interval '1 day') at time zone 'Asia/Manila';
  for j in 1..10+i loop
   person:=people[j];ref:=k||'-history-'||i||'-'||j;hist_order:=gen_random_uuid();
   hist_quote:=gen_random_uuid();hist_line:=gen_random_uuid();hist_alloc:=gen_random_uuid();
   insert into merch_orders.quotes(id,buyer,cart_revision,rate,warehouse,carrier,provider,fee,amount,expires_at,terms) values(hist_quote,person,i+1,rate,k,'demo carrier','demo',100,1100,start_at+interval '15 minutes','{}');
   insert into merch_orders.orders(id,quote_id,buyer,created_at,expires_at,state,provider,warehouse,carrier,amount,fee,payment_ref,paid_at) values(hist_order,hist_quote,person,start_at,start_at+interval '15 minutes','paid','demo',k,'demo carrier',1100,100,ref,start_at+interval '1 minute');
   insert into merch_orders.order_lines(id,order_id,listing_id,sku,title,quantity,price,net_price) values(hist_line,hist_order,listing,k,'[DEMO] Harbor Tales — Illustrated Keychain',1,1000,1000);
   insert into merch_orders.allocations(id,line_id,lot_id,units,unit_cost,state) values(hist_alloc,hist_line,k,1,500,'paid');
   insert into merch_orders.payment_events values('demo',ref,ref,hist_order,1100,'PHP',start_at+interval '1 minute','paid');
   insert into merch_orders.fulfillments(event_ref,allocation_id,kind,units,occurred_at,evidence_ref,tracking_ref) values(ref||'-dispatch',hist_alloc,'dispatch',1,start_at+interval '1 day',ref,ref);
   insert into merch_orders.fulfillments(event_ref,allocation_id,kind,units,occurred_at,evidence_ref,parent_ref) values(ref||'-delivery',hist_alloc,'delivery',1,start_at+interval '2 days',ref,ref||'-dispatch');
  end loop;
  for closed_day in select x::date from generate_series(month_key::timestamp,(month_key+interval '1 month'-interval '1 day')::timestamp,interval '1 day') x loop
   perform merch_analytics.close_commercial_day(closed_day,merch_analytics.commercial_digest(closed_day),'DEMO reconciliation: '||k);
  end loop;
  packet:=department_transport.finance_month_candidate(month_key,1,statement_timestamp());
  if packet is null or packet->>'coverage'<>'released' then raise exception 'Demo month % did not release: %',month_key,packet;end if;
  if not exists(select 1 from jsonb_array_elements(packet->'rows') x where x->>'sku_id'=k and (x->>'sold_units')::integer=10+i and (x->>'recognized_net_sales_centavos')::bigint=(10+i)*1000 and (x->>'matched_cogs_centavos')::bigint=(10+i)*500 and (x->>'gross_margin_centavos')::bigint=(10+i)*500) then raise exception 'Merch source reconciliation mismatch %',packet;end if;
 end loop;
 end;
 declare m date:=(date_trunc('month',now() at time zone 'Asia/Manila')-interval '6 months')::date; packet jsonb; digest text; cutoff timestamptz:=statement_timestamp(); v jsonb;
 begin
 perform set_config('request.jwt.claim.sub',buyer::text,true);
 begin perform public.merch_bi_closed_months();raise exception 'BI TEST FAIL customer access';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claim.sub',maker::text,true);
 v:=public.merch_bi_closed_months();
 if jsonb_array_length(v)<>6 or v->0->>'status'<>'not_approved' or v->0->>'value' is not null then raise exception 'Missing approval not distinguished %',v;end if;
 packet:=department_transport.finance_month_candidate(m,1,cutoff);
 digest:=encode(sha256(convert_to(packet::text,'UTF8')),'hex');
 insert into department_transport.finance_release(month,revision,through_time,digest,reconciliation_ref,disclosure_ref,approved_from,expires_at,approved_by) values(m,1,cutoff,digest,'rollback only','rollback only',now()-interval '1 minute',now()+interval '1 day',maker);
 v:=public.merch_bi_finance_cube();
 if v->0->>'status'<>'released' or v->0->'rows'->0->>'sold_units'<>'10' or jsonb_typeof(v->0->'rows'->0->'sold_units')<>'string' then raise exception 'Cube exact row mismatch %',v;end if;
 v:=public.merch_bi_closed_months();
 if v->0->>'status'<>'verified' or v->0->>'value'<>'10' then raise exception 'Approved exact source total mismatch %',v;end if;
 update department_transport.finance_release set expires_at=now()-interval '1 second' where month=m and revision=1;
 v:=public.merch_bi_closed_months();
 if v->0->>'status'<>'expired' or v->0->>'value' is not null then raise exception 'Expired value leaked';end if;
 update department_transport.finance_release set expires_at=now()+interval '1 day',digest=repeat('0',64) where month=m and revision=1;
 v:=public.merch_bi_closed_months();
 if v->0->>'status'<>'source_changed' or v->0->>'value' is not null then raise exception 'Changed source value leaked';end if;
 update department_transport.finance_release set revoked_at=now(),withdrawn_by=maker where month=m and revision=1;
 v:=public.merch_bi_finance_cube();
 if v->0->>'status'<>'withdrawn' or v->0->'rows'<>'[]'::jsonb then raise exception 'Withdrawn cube facts leaked';end if;
 v:=public.merch_bi_closed_months();
 if v->0->>'status'<>'withdrawn' or v->0->>'value' is not null then raise exception 'Withdrawn value leaked';end if;
 end;
end $test$;
rollback;