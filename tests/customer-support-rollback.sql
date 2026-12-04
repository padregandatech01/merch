-- Run after migration in an isolated transaction; never persist fixtures.
begin;
do $test$
declare supplier uuid:=gen_random_uuid(); maker uuid:=gen_random_uuid(); checker uuid:=gen_random_uuid(); app uuid:=gen_random_uuid(); qual uuid:=gen_random_uuid(); item uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); prev uuid:=gen_random_uuid(); next_id uuid:=gen_random_uuid(); d uuid:=gen_random_uuid(); nd uuid:=gen_random_uuid(); stamp timestamptz; k text:='rollback-'||gen_random_uuid()::text; day date:=(now() at time zone 'Asia/Manila')::date; terms jsonb; next_terms jsonb; old_end timestamptz; result jsonb; other uuid:=gen_random_uuid(); paid_at timestamptz:=now(); buyer uuid:=gen_random_uuid(); rate uuid:=gen_random_uuid(); quote uuid:=gen_random_uuid(); ord uuid:=gen_random_uuid(); line uuid:=gen_random_uuid(); alloc uuid:=gen_random_uuid(); req uuid; listing uuid:=gen_random_uuid(); at_time timestamptz:=now()-interval '2 hours';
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
 insert into merch_orders.shipping_rates(id,postal_code,municipality,warehouse,carrier,provider,approval_ref,fee_centavos,max_units,valid_from,valid_until) values(rate,'5800','Test',k,'test','paymongo',k,100,10,at_time-interval '1 day',now()+interval '1 day');
 insert into merch_orders.quotes(id,buyer,cart_revision,rate,warehouse,carrier,provider,fee,amount,expires_at,terms) values(quote,buyer,1,rate,k,'test','paymongo',100,2100,at_time+interval '15 minutes','{}');
 insert into merch_orders.orders(id,quote_id,buyer,created_at,expires_at,state,provider,warehouse,carrier,amount,fee,payment_ref,paid_at) values(ord,quote,buyer,at_time,at_time+interval '15 minutes','paid','paymongo',k,'test',2100,100,k,at_time);
 insert into merch_orders.order_lines(id,order_id,listing_id,sku,title,quantity,price,net_price) values(line,ord,listing,k,'Rollback order line',2,1000,1000);
 insert into merch_orders.allocations(id,line_id,lot_id,units,unit_cost,state) values(alloc,line,k,2,500,'paid');
 insert into merch_orders.payment_events values('paymongo',k,k,ord,2100,'PHP',at_time,'paid'),('paymongo',k||'extra',k||'extra',ord,2100,'PHP',at_time,'overcharge_refund_due');
 perform set_config('request.jwt.claim.sub',buyer::text,true);
 req:=public.merch_request_remedy(line,'cancel',1,'change_of_mind');
 update merch_orders.requests set requested_at=at_time+interval '1 minute' where id=req;
 begin perform public.merch_support_workspace('open',1);raise exception 'TEST FAIL buyer accessed queue';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claim.sub',maker::text,true);
 result:=public.merch_support_workspace('open',1);
 if not exists(select 1 from jsonb_array_elements(result->'rows') z where z->>'id'=req::text and z->>'reason'='change_of_mind' and z->>'candidate' is null) then raise exception 'Open request missing';end if;
 result:=public.merch_support_workspace('payments',1);
 if not exists(select 1 from jsonb_array_elements(result->'rows') z where z->>'order_id'=ord::text and z->>'remaining'='2100') then raise exception 'Payment case missing';end if;
 insert into merch_orders.fulfillments(event_ref,allocation_id,kind,units,occurred_at,evidence_ref,tracking_ref) values(k||'dispatch',alloc,'dispatch',1,at_time+interval '2 minutes',k,k);
 insert into merch_orders.fulfillments(event_ref,allocation_id,kind,units,occurred_at,evidence_ref,parent_ref) values(k||'delivery',alloc,'delivery',1,at_time+interval '3 minutes',k,k||'dispatch'),(k||'cancel',alloc,'cancel_unshipped',1,at_time+interval '2 minutes',k,null);
 if exists(select 1 from merch_orders.cancel_resolution_candidate(req)) then raise exception 'Premature closure';end if;
 perform public.merch_confirm_refund(k||'refund',ord,k,line,1,1000,at_time+interval '4 minutes','test finance evidence',k||'refund-provider');
 if not exists(select 1 from merch_orders.cancel_resolution_candidate(req)) then raise exception 'Missing exact candidate';end if;
 begin perform public.merch_resolve_matched_cancellation(req,k||'cancel',k||'refund','test review');raise exception 'TEST FAIL undelegated closure';exception when insufficient_privilege then null;end;
 insert into commercial_work.delegation(user_id,scope,authority_ref,valid_from,valid_until) values(maker,'payment','test',now()-interval '1 day',now()+interval '1 day');
 begin perform public.merch_resolve_matched_cancellation(req,k||'cancel',k||'wrong','test review');raise exception 'TEST FAIL wrong refund';exception when others then if sqlerrm like 'TEST FAIL%' then raise;end if;end;
 perform public.merch_resolve_matched_cancellation(req,k||'cancel',k||'refund','test review');
 if not exists(select 1 from merch_orders.cancellation_resolution_link where request_id=req) or (select state from merch_orders.requests where id=req)<>'resolved' then raise exception 'Closure not linked';end if;
 if exists(select 1 from merch_orders.cancel_resolution_candidate(req)) then raise exception 'Resolved candidate reused';end if;
 result:=public.merch_support_workspace('history',1);
 if not exists(select 1 from jsonb_array_elements(result->'rows') z where z->>'id'=req::text and z->>'linked_refund'=k||'refund') then raise exception 'History evidence missing';end if;
end $test$;
rollback;