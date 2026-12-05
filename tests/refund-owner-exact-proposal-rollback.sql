-- Slice 13F-A, isolated rollback-only test. Apply both migrations to a disposable database first.
-- Run after migration in an isolated transaction; never persist fixtures.
begin;
do $test$
declare supplier uuid:=gen_random_uuid(); maker uuid:=gen_random_uuid(); checker uuid:=gen_random_uuid(); app uuid:=gen_random_uuid(); qual uuid:=gen_random_uuid(); item uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); prev uuid:=gen_random_uuid(); next_id uuid:=gen_random_uuid(); d uuid:=gen_random_uuid(); nd uuid:=gen_random_uuid(); stamp timestamptz; k text:='rollback-'||gen_random_uuid()::text; day date:=(now() at time zone 'Asia/Manila')::date; terms jsonb; next_terms jsonb; old_end timestamptz; result jsonb; key_value text; digest_value text; assessment uuid; owner_assessment uuid; owner_proposal uuid; packet jsonb; exact_amount bigint; owner_key text;  other uuid:=gen_random_uuid(); paid_at timestamptz:=now(); buyer uuid:=gen_random_uuid(); rate uuid:=gen_random_uuid(); quote uuid:=gen_random_uuid(); ord uuid:=gen_random_uuid(); line uuid:=gen_random_uuid(); alloc uuid:=gen_random_uuid(); req uuid; listing uuid:=gen_random_uuid(); at_time timestamptz:=now()-interval '2 hours';
begin
 insert into auth.users(id,email,email_confirmed_at,raw_user_meta_data,raw_app_meta_data) values(supplier,k||'s@example.invalid',now(),'{}','{}'),(maker,k||'m@example.invalid',now(),'{}','{}'),(checker,k||'c@example.invalid',now(),'{}','{}');
 insert into public.staff_roles(user_id,role) values(maker,'dept_admin'),(checker,'dept_admin');
 insert into public.portal_accounts(user_id,account_type,display_name,status) values(supplier,'wholesaler','Rollback fixture','active') on conflict(user_id) do update set account_type='wholesaler',status='active';
 insert into public.supplier_relationships(user_id,supplier_type,invited_email,status) values(supplier,'wholesaler',k||'s@example.invalid','completed');
 insert into public.supplier_applications(id,user_id,legal_name,contact_email,capability_statement,affirmed,status,reviewed_at) values(app,supplier,'Rollback fixture',k||'s@example.invalid','Temporary test fixture only',true,'verified',now()) returning updated_at into stamp;
 insert into supply_work.qualifications(id,application_id,owner_id,supplier_role,application_revision,reviewer_id,evidence_ref,assessment) values(qual,app,supplier,'wholesaler',stamp,checker,'test evidence','Rollback qualification');
 insert into supply_work.items(id,owner_id,application_id,supplier_role,head,external_key) values(item,supplier,app,'wholesaler',1,k);
 terms:=jsonb_build_object('namespace',k,'external_id','title1','season','s1','episodes','e1','language','Japanese','territories','PH','platform','Web','valid_from',(day-60)::text,'valid_until',(day+10)::text,'price_centavos',1000,'manifest','episode','authority_claim','test');
 insert into supply_work.revisions(item_id,revision,state,title,fields,application_revision,qualification_id) values(item,1,'submitted','Rollback title',terms,stamp,qual);
 insert into commercial_work.budget(id,related_ref,label,ceiling,owner_evidence,valid_until) values(b,k,'Rollback budget',5000,'test',now()+interval '30 days');
 insert into commercial_work.request(id,item_id,revision,stage,budget_id,amount,quantity,exclusive,scope,requested_by,expires_at) values(prev,item,1,'wholesale',b,1000,2,false,'test',maker,now()+interval '2 days');
 insert into commercial_work.review(request_id,kind,actor,evidence) values(prev,'routine',checker,'test prior approval');
 insert into commercial_work.contract(request_id,contract_ref,notice_ref,recorded_by) values(prev,k,'test',maker);
 insert into commercial_work.delivery(id,request_id,subject_ref,quantity,delivery_ref,submitted_by) values(d,prev,k,2,k,supplier);
 insert into commercial_work.acceptance(delivery_id,accepted_units,payable,acceptance_ref,invoice_ref,actor) values(d,2,1000,k,k,checker);


 insert into auth.users(id,email,email_confirmed_at,raw_user_meta_data,raw_app_meta_data) values(buyer,k||'buyer@example.invalid',now(),'{}','{}');
 insert into public.portal_accounts(user_id,account_type,display_name,status) values(buyer,'buyer','Rollback buyer','active') on conflict(user_id) do update set account_type='buyer',status='active';
 insert into merch_stock.lots(lot_id,sku,warehouse,acquisition,contract_ref,inspection_line_ref,ownership_ref,eligibility_ref,accepted,quarantined,accepted_at) values(k,k,k,'wholesale',k,k,k,k,2,0,at_time);
 insert into merch_orders.shipping_rates(id,postal_code,municipality,warehouse,carrier,provider,approval_ref,fee_centavos,max_units,valid_from,valid_until) values(rate,'5800','Test',k,'test','paymongo',k,10000,10,at_time-interval '1 day',now()+interval '1 day');
 insert into merch_orders.quotes(id,buyer,cart_revision,rate,warehouse,carrier,provider,fee,amount,expires_at,terms) values(quote,buyer,1,rate,k,'test','paymongo',10000,210000,at_time+interval '15 minutes','{}');
 insert into merch_orders.orders(id,quote_id,buyer,created_at,expires_at,state,provider,warehouse,carrier,amount,fee,payment_ref,paid_at) values(ord,quote,buyer,at_time,at_time+interval '15 minutes','paid','paymongo',k,'test',210000,10000,k,at_time);
 insert into merch_orders.order_lines(id,order_id,listing_id,sku,title,quantity,price,net_price) values(line,ord,listing,k,'Rollback order line',2,100000,100000);
 insert into merch_orders.allocations(id,line_id,lot_id,units,unit_cost,state) values(alloc,line,k,2,500,'paid');
 insert into merch_orders.payment_events values('paymongo',k,k,ord,210000,'PHP',at_time,'paid'),('paymongo',k||'extra',k||'extra',ord,210000,'PHP',at_time,'overcharge_refund_due');
 insert into commercial_work.delegation(user_id,scope,authority_ref,valid_from,valid_until) values(maker,'payment',k,at_time,now()+interval '1 day'),(maker,'finance',k,at_time,now()+interval '1 day'),(checker,'finance',k,at_time,now()+interval '1 day');
 key_value:=jsonb_build_array('paymongo',k||'extra')::text;

 perform set_config('request.jwt.claim.sub',buyer::text,true);
 begin perform public.commercial_refund_exception_workspace('open',1);raise exception 'TEST FAIL customer queue';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claim.sub',maker::text,true);
 select commercial_work.refund_exception_digest(snapshot) into strict digest_value from commercial_work.refund_exception_source where source_key=key_value;
 result:=public.commercial_refund_exception_workspace('open',1);
 if not exists(select 1 from jsonb_array_elements(result->'rows') x where x->>'key'=key_value and x->>'status'='unassessed' and x->>'can_assess'='true') then raise exception 'Exception queue missing %',result;end if;
 begin perform public.commercial_assess_refund_exception(key_value,'wrong','reconcile',k);raise exception 'TEST FAIL stale digest';exception when others then if sqlerrm like 'TEST FAIL%' then raise;end if;end;
 
 assessment:=public.commercial_assess_refund_exception(key_value,digest_value,'owner_review',k);
 begin perform public.commercial_review_refund_exception(assessment,true,k);raise exception 'TEST FAIL self review';exception when others then if sqlerrm like 'TEST FAIL%' then raise;end if;end;
 perform set_config('request.jwt.claim.sub',checker::text,true);
 perform public.commercial_review_refund_exception(assessment,true,k);
 result:=public.commercial_refund_exception_workspace('open',1);
 if not exists(select 1 from jsonb_array_elements(result->'rows') x where x->>'assessment_id'=assessment::text and x->>'status'='ready_for_owner_intake') then raise exception 'Assessment status missing %',result;end if;
 if exists(select 1 from merch_orders.cash_refunds where order_id=ord) then raise exception 'Assessment created refund';end if;


 owner_key:=key_value;
 perform set_config('request.jwt.claim.sub',maker::text,true);
 if commercial_work.refund_owner_amount('{"currency":"USD","recorded_refunded":"0","amount":"1000","reason":"refund_due"}'::jsonb) is not null then raise exception 'Foreign currency accepted';end if;
 if commercial_work.refund_owner_amount('{"currency":"PHP","recorded_refunded":"1","amount":"1000","reason":"refund_due"}'::jsonb) is not null then raise exception 'Prior refund accepted';end if;
 if commercial_work.refund_owner_amount('{"currency":"PHP","recorded_refunded":"0","amount":"1000","reason":"wrong_amount"}'::jsonb) is not null then raise exception 'Uncertain payment accepted';end if;
 select commercial_work.refund_exception_digest(snapshot),commercial_work.refund_owner_amount(snapshot)
 into strict digest_value,exact_amount from commercial_work.refund_exception_source where source_key=owner_key;
 if exact_amount is null or exact_amount<=0 then raise exception 'Fixture missing exact eligible amount';end if;
 owner_assessment:=assessment;
 perform set_config('request.jwt.claim.sub',buyer::text,true);
 begin perform public.commercial_owner_refund_proposals(owner_assessment);raise exception 'TEST FAIL customer access';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claim.sub',maker::text,true);
 begin perform public.commercial_propose_owner_refund(owner_assessment,exact_amount+1,k);raise exception 'TEST FAIL wrong amount';exception when others then if sqlerrm like 'TEST FAIL%' then raise;end if;end;
 owner_proposal:=public.commercial_propose_owner_refund(owner_assessment,exact_amount,k);
 if commercial_work.refund_owner_packet(owner_proposal) is not null then raise exception 'Packet before exact review';end if;
 begin perform public.commercial_propose_owner_refund(owner_assessment,exact_amount,k);raise exception 'TEST FAIL duplicate proposal';exception when others then if sqlerrm like 'TEST FAIL%' then raise;end if;end;
 begin perform public.commercial_review_owner_refund(owner_proposal,true,k);raise exception 'TEST FAIL self review';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claim.sub',checker::text,true);
 perform public.commercial_review_owner_refund(owner_proposal,true,k);
 packet:=commercial_work.refund_owner_packet(owner_proposal);
 if packet is null or packet->>'amount_centavos' is distinct from exact_amount::text or packet->>'source_digest' is distinct from digest_value
 or packet->>'department'<>'merch' or packet ?| array['order_id','charge','provider','source_key','evidence_ref','email'] then raise exception 'Incorrect minimized packet';end if;
 if packet::text like '%'||k||'%' then raise exception 'Raw fixture reference leaked';end if;
 if not commercial_work.refund_owner_current(owner_proposal) then raise exception 'Reviewed proposal not current';end if;
 if exists(select 1 from merch_orders.cash_refunds where order_id=ord) then raise exception 'Proposal changed cash ledger';end if;
 update commercial_work.delegation set valid_until=now()-interval '1 minute' where user_id=checker and scope='finance';
 if commercial_work.refund_owner_current(owner_proposal) or commercial_work.refund_owner_packet(owner_proposal) is not null then raise exception 'Expired authority left packet active';end if;

 result:=public.commercial_refund_exception_workspace('open',1);
 if not exists(select 1 from jsonb_array_elements(result->'rows') x where x->>'assessment_id'=assessment::text and x->>'status'='authority_changed') then raise exception 'Expired review authority not reflected';end if;
 result:=public.commercial_refund_exception_workspace('history',1);
 if not exists(select 1 from jsonb_array_elements(result->'rows') x where x->>'assessment_id'=assessment::text and x->>'review_evidence'=k) then raise exception 'Review evidence absent';end if;
end $test$;
rollback;