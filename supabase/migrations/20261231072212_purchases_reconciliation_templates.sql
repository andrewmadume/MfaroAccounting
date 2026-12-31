-- Additive Phase 1 extension. Existing company data and posted journals are retained.
alter table public.companies add column document_settings jsonb not null default '{}'::jsonb;
alter table public.companies add column purchase_seq bigint not null default 0;
alter table public.companies alter column modules set default array['Sales','Customers','Purchases','Suppliers','Expenses','Banking','Accounting','Reports'];
update public.companies set modules=array_append(modules,'Purchases') where not ('Purchases'=any(modules));
alter table public.contacts add column address text not null default '' check(length(address)<=600);
alter table public.contacts add column delivery_address text not null default '' check(length(delivery_address)<=600);
alter table public.contacts add column tax_number text not null default '' check(length(tax_number)<=160);
alter table public.invoices add column details jsonb not null default '{}'::jsonb;
create function private.seed_phase1_accounts() returns trigger language plpgsql security definer set search_path='' as $$begin
 insert into public.accounts values(new.id,'1200','Input tax receivable','asset'),(new.id,'2200','Customer credits payable','liability');return new;end$$;
revoke all on function private.seed_phase1_accounts() from public,anon,authenticated;
create trigger phase1_accounts after insert on public.companies for each row execute function private.seed_phase1_accounts();
insert into public.accounts select id,'1200','Input tax receivable','asset' from public.companies on conflict do nothing;
insert into public.accounts select id,'2200','Customer credits payable','liability' from public.companies on conflict do nothing;
alter table public.journal_lines add constraint journal_line_tenant_position unique(company_id,journal_id,position);
create table public.purchase_orders(
 id uuid primary key,company_id uuid not null references public.companies,number text not null,supplier_id uuid not null,
 date date not null,expected date not null check(expected>=date),reference text not null default '' check(length(reference)<=120),account text not null,
 status text not null default 'draft' check(status in ('draft','approved','partial','received','billed')),
 net numeric(20,2) not null check(net>0),tax numeric(20,2) not null check(tax>=0),total numeric(20,2) not null check(total=net+tax),created_by uuid not null references auth.users,
 unique(company_id,id),unique(company_id,number),foreign key(company_id,supplier_id) references public.contacts(company_id,id),foreign key(company_id,account) references public.accounts(company_id,code)
);
create index purchase_orders_company on public.purchase_orders(company_id,date);
create table public.purchase_order_items(
 company_id uuid not null,order_id uuid not null,position integer not null check(position>=0),description text not null check(length(description) between 1 and 1000),quantity numeric(20,6) not null check(quantity>0),price numeric(20,6) not null check(price>0),tax numeric(8,4) not null check(tax between 0 and 100),
 primary key(order_id,position),unique(company_id,order_id,position),foreign key(company_id,order_id) references public.purchase_orders(company_id,id) on delete cascade
);
create table public.goods_receipts(
 id uuid primary key,company_id uuid not null,order_id uuid not null,date date not null,reference text not null default '' check(length(reference)<=120),
 unique(company_id,id,order_id),foreign key(company_id,order_id) references public.purchase_orders(company_id,id)
);
create index goods_receipts_order on public.goods_receipts(company_id,order_id);
create table public.goods_receipt_items(
 company_id uuid not null,receipt_id uuid not null,order_id uuid not null,position integer not null,quantity numeric(20,6) not null check(quantity>0),
 primary key(receipt_id,position),foreign key(company_id,receipt_id,order_id) references public.goods_receipts(company_id,id,order_id),foreign key(company_id,order_id,position) references public.purchase_order_items(company_id,order_id,position)
);
create table public.supplier_bills(
 id uuid primary key,company_id uuid not null references public.companies,number text not null,supplier_id uuid not null,order_id uuid,
 date date not null,due date not null check(due>=date),reference text not null check(length(trim(reference)) between 1 and 120),account text not null,recover_tax boolean not null default false,
 net numeric(20,2) not null check(net>0),tax numeric(20,2) not null check(tax>=0),total numeric(20,2) not null check(total=net+tax),paid numeric(20,2) not null default 0 check(paid>=0 and paid<=total),status text not null default 'draft' check(status in ('draft','posted')),created_by uuid not null references auth.users,
 unique(company_id,id),unique(company_id,number),unique(company_id,order_id),foreign key(company_id,supplier_id) references public.contacts(company_id,id),foreign key(company_id,order_id) references public.purchase_orders(company_id,id),foreign key(company_id,account) references public.accounts(company_id,code)
);
create unique index supplier_reference_unique on public.supplier_bills(company_id,supplier_id,lower(reference));
create index supplier_bills_company on public.supplier_bills(company_id,date);
create table public.supplier_bill_items(
 company_id uuid not null,bill_id uuid not null,position integer not null check(position>=0),description text not null check(length(description) between 1 and 1000),quantity numeric(20,6) not null check(quantity>0),price numeric(20,6) not null check(price>0),tax numeric(8,4) not null check(tax between 0 and 100),
 primary key(bill_id,position),foreign key(company_id,bill_id) references public.supplier_bills(company_id,id) on delete cascade
);
create table public.supplier_payments(
 id uuid primary key,company_id uuid not null,bill_id uuid not null,date date not null,amount numeric(20,2) not null check(amount>0),journal_id uuid not null,
 foreign key(company_id,bill_id) references public.supplier_bills(company_id,id),foreign key(company_id,journal_id) references public.journals(company_id,id)
);
create index supplier_payments_company on public.supplier_payments(company_id,bill_id);
create table public.bank_statements(
 id uuid primary key,company_id uuid not null references public.companies,name text not null check(length(trim(name)) between 1 and 160),account text not null default '1000' check(account='1000'),from_date date not null,to_date date not null check(to_date>=from_date),opening numeric(20,2) not null,closing numeric(20,2) not null,
 status text not null default 'open' check(status in ('open','finalized')),book_balance numeric(20,2),adjustment numeric(20,2),finalized_by uuid references auth.users,finalized_at timestamptz,
 unique(company_id,id),unique(company_id,from_date),foreign key(company_id,account) references public.accounts(company_id,code)
);
create index bank_statements_company on public.bank_statements(company_id,to_date);
create table public.bank_statement_lines(
 id uuid primary key,company_id uuid not null,statement_id uuid not null,external_id text not null check(length(trim(external_id)) between 1 and 160),date date not null,description text not null check(length(trim(description)) between 1 and 500),amount numeric(20,2) not null check(amount<>0),journal_id uuid,position integer,
 unique(company_id,external_id),unique(company_id,journal_id,position),check((journal_id is null)=(position is null)),foreign key(company_id,statement_id) references public.bank_statements(company_id,id) on delete cascade,foreign key(company_id,journal_id,position) references public.journal_lines(company_id,journal_id,position)
);
create index bank_lines_statement on public.bank_statement_lines(company_id,statement_id);
do $$declare t text;begin foreach t in array array['purchase_orders','purchase_order_items','goods_receipts','goods_receipt_items','supplier_bills','supplier_bill_items','supplier_payments','bank_statements','bank_statement_lines'] loop
 execute format('alter table public.%I enable row level security',t);execute format('revoke all on public.%I from anon,authenticated',t);execute format('grant select on public.%I to authenticated',t);execute format('create policy tenant_read on public.%I for select to authenticated using (private.has_member(company_id))',t);
 end loop;end$$;
-- Numeric NaN/Infinity must not satisfy financial equality checks.
do $$declare pair text[];begin foreach pair slice 1 in array array[['invoices','net,tax,total,paid'],['invoice_items','quantity,price,tax'],['journal_lines','debit,credit'],['payments','amount'],['expenses','amount'],['purchase_orders','net,tax,total'],['purchase_order_items','quantity,price,tax'],['goods_receipt_items','quantity'],['supplier_bills','net,tax,total,paid'],['supplier_bill_items','quantity,price,tax'],['supplier_payments','amount'],['bank_statements','opening,closing'],['bank_statement_lines','amount']] loop
 execute format('alter table public.%I add constraint finite_amounts check (%s)',pair[1],(select string_agg(format('%I::text not in (''NaN'',''Infinity'',''-Infinity'')',col),' and ') from unnest(string_to_array(pair[2],',')) col));end loop;end$$;
create function private.amount_value(v text,places integer default 2,signed boolean default false) returns numeric language plpgsql immutable set search_path='' as $$begin
 if v is null or v !~ ('^'||case when signed then '-?' else '' end||'[0-9]{1,12}([.][0-9]{1,'||places||'})?$') then raise exception 'Invalid decimal amount';end if;return v::numeric;end$$;
create function private.item_totals(items jsonb) returns jsonb language plpgsql immutable set search_path='' as $$declare l jsonb;q numeric;p numeric;r numeric;net numeric:=0;tax numeric:=0;val numeric;begin
 if jsonb_typeof(items) is distinct from 'array' or jsonb_array_length(items) not between 1 and 200 then raise exception 'Add between 1 and 200 items';end if;
 for l in select * from jsonb_array_elements(items) loop
 if length(trim(coalesce(l->>'description',''))) not between 1 and 1000 then raise exception 'Item description is required';end if;
 q:=private.amount_value(l->>'quantity',6);p:=private.amount_value(l->>'price',6);r:=private.amount_value(l->>'tax',4);if q<=0 or p<=0 or r>100 then raise exception 'Invalid quantity, price or tax';end if;
 val:=round(q*p,2);net:=net+val;tax:=tax+round(val*r/100,2);end loop;
 if net<=0 or net+tax>999999999999 then raise exception 'Document amount exceeds supported limit or rounds to zero';end if;
 return jsonb_build_object('net',net,'tax',tax,'total',net+tax);end$$;
create function private.valid_purchase_account(cid uuid,code text) returns boolean language sql stable set search_path='' as $$select exists(select 1 from public.accounts where company_id=cid and accounts.code=valid_purchase_account.code and type in ('expense','asset') and accounts.code not in ('1000','1100','1200'))$$;
revoke all on function private.amount_value(text,integer,boolean),private.item_totals(jsonb),private.valid_purchase_account(uuid,text) from public,anon,authenticated;
-- Trusted command helpers. These are not client-callable entry points.
create function private.purchase_items(cid uuid,oid uuid,is_bill boolean default false) returns jsonb language sql stable set search_path='' as $$
 select coalesce(jsonb_agg(jsonb_build_object('description',description,'quantity',quantity::text,'price',price::text,'tax',tax::text) order by position),'[]') from (
 select position,description,quantity,price,tax from public.purchase_order_items where company_id=cid and order_id=oid and not is_bill
 union all select position,description,quantity,price,tax from public.supplier_bill_items where company_id=cid and bill_id=oid and is_bill) x
$$;
create function private.received(cid uuid,oid uuid,pos integer) returns numeric language sql stable set search_path='' as $$select coalesce(sum(quantity),0) from public.goods_receipt_items where company_id=cid and order_id=oid and position=pos$$;
create function private.purchase_command(cid uuid,a jsonb,r text) returns void language plpgsql set search_path='' as $$
declare typ text:=a->>'type';v jsonb;l jsonb;its jsonb;t jsonb;ls jsonb;o public.purchase_orders%rowtype;b public.supplier_bills%rowtype;
iid uuid;sid uuid;oid uuid;rid uuid;jid uuid;acc text;ref text;dt date;due_dt date;seq bigint;n integer:=0;pos integer;q numeric;amt numeric;recover boolean;
begin
 if typ='purchaseOrder' or typ='billDraft' then
 v:=case when typ='purchaseOrder' then a->'order' else a->'bill' end;iid:=(v->>'id')::uuid;sid:=(v->>'supplierId')::uuid;oid:=nullif(v->>'orderId','')::uuid;its:=v->'items';acc:=v->>'account';dt:=(v->>'date')::date;
 due_dt:=(case when typ='purchaseOrder' then v->>'expected' else v->>'due' end)::date;ref:=trim(coalesce(v->>'reference',''));recover:=coalesce((v->>'recoverTax')::boolean,false);
 if typ='billDraft' and oid is not null then
 select * into o from public.purchase_orders where company_id=cid and id=oid and status='received';if not found then raise exception 'Order must be fully received before billing';end if;
 sid:=o.supplier_id;acc:=o.account;its:=private.purchase_items(cid,oid);end if;
 if not exists(select 1 from public.contacts where company_id=cid and id=sid and kind='supplier') then raise exception 'Supplier not found';end if;
 if dt is null or due_dt is null or due_dt<dt or length(ref)>120 or (typ='billDraft' and length(ref)=0) or not private.valid_purchase_account(cid,acc) then raise exception 'Invalid dates, reference or purchase account';end if;
 t:=private.item_totals(its);update public.companies set purchase_seq=purchase_seq+1 where id=cid returning purchase_seq into seq;
 if typ='purchaseOrder' then
 insert into public.purchase_orders(id,company_id,number,supplier_id,date,expected,reference,account,net,tax,total,created_by) values(iid,cid,'PO-'||lpad(seq::text,4,'0'),sid,dt,due_dt,ref,acc,(t->>'net')::numeric,(t->>'tax')::numeric,(t->>'total')::numeric,auth.uid());
 else
 insert into public.supplier_bills(id,company_id,number,supplier_id,order_id,date,due,reference,account,recover_tax,net,tax,total,created_by) values(iid,cid,'BILL-'||lpad(seq::text,4,'0'),sid,oid,dt,due_dt,ref,acc,recover,(t->>'net')::numeric,(t->>'tax')::numeric,(t->>'total')::numeric,auth.uid());end if;
 for l in select * from jsonb_array_elements(its) loop
 if typ='purchaseOrder' then insert into public.purchase_order_items values(cid,iid,n,trim(l->>'description'),(l->>'quantity')::numeric,(l->>'price')::numeric,(l->>'tax')::numeric);
 else insert into public.supplier_bill_items values(cid,iid,n,trim(l->>'description'),(l->>'quantity')::numeric,(l->>'price')::numeric,(l->>'tax')::numeric);end if;n:=n+1;end loop;
 elsif typ='approveOrder' then
 select * into o from public.purchase_orders where company_id=cid and id=(a->>'id')::uuid and status='draft';if not found then raise exception 'Draft order not found';end if;
 if r<>'owner' and o.created_by=auth.uid() then raise exception 'A different accountant must approve this order';end if;update public.purchase_orders set status='approved' where id=o.id;
 elsif typ='receiveOrder' then
 v:=a->'receipt';rid:=(v->>'id')::uuid;oid:=(v->>'orderId')::uuid;dt:=(v->>'date')::date;ref:=trim(coalesce(v->>'reference',''));
 select * into o from public.purchase_orders where company_id=cid and id=oid and status in ('approved','partial');if not found or dt is null or dt<o.date or length(ref)>120 then raise exception 'Invalid receipt or order';end if;
 if jsonb_typeof(v->'items') is distinct from 'array' or jsonb_array_length(v->'items') not between 1 and 200 then raise exception 'Enter receipt quantities';end if;
 insert into public.goods_receipts(id,company_id,order_id,date,reference) values(rid,cid,oid,dt,ref);
 for l in select * from jsonb_array_elements(v->'items') loop
 pos:=(l->>'position')::integer;q:=private.amount_value(l->>'quantity',6);
 if q<=0 or not exists(select 1 from public.purchase_order_items where company_id=cid and order_id=oid and position=pos and private.received(cid,oid,pos)+q<=quantity) then raise exception 'Receipt exceeds outstanding order quantity';end if;
 insert into public.goods_receipt_items values(cid,rid,oid,pos,q);end loop;
 update public.purchase_orders set status=case when exists(select 1 from public.purchase_order_items i where i.order_id=oid and private.received(cid,oid,i.position)<>i.quantity) then 'partial' else 'received' end where id=oid;
 elsif typ='postBill' then
 select * into b from public.supplier_bills where company_id=cid and id=(a->>'id')::uuid and status='draft';if not found or (a->>'date')::date is distinct from b.date then raise exception 'Choose a draft bill and its original posting date';end if;
 if r<>'owner' and b.created_by=auth.uid() then raise exception 'A different accountant must approve this bill';end if;
 if b.order_id is not null then
 select * into o from public.purchase_orders where company_id=cid and id=b.order_id;
 if o.status<>'received' or o.supplier_id<>b.supplier_id or o.account<>b.account or o.total<>b.total or private.purchase_items(cid,o.id)<>private.purchase_items(cid,b.id,true) or exists(select 1 from public.purchase_order_items i where i.order_id=o.id and private.received(cid,o.id,i.position)<>i.quantity) then raise exception 'Three-way matching failed';end if;end if;
 ls:=jsonb_build_array(jsonb_build_object('account',b.account,'debit',case when b.recover_tax then b.net else b.total end,'credit',0),jsonb_build_object('account','2000','debit',0,'credit',b.total));
 if b.recover_tax and b.tax>0 then ls:=ls||jsonb_build_array(jsonb_build_object('account','1200','debit',b.tax,'credit',0));end if;
 perform private.post_journal(cid,b.date,'Supplier bill '||b.number,b.id::text,ls);
 update public.supplier_bills set status='posted' where id=b.id;update public.purchase_orders set status='billed' where id=b.order_id;
 elsif typ='supplierPayment' then
 select * into b from public.supplier_bills where company_id=cid and id=(a->>'id')::uuid and status='posted';amt:=private.amount_value(a->>'amount');dt:=(a->>'date')::date;
 if not found or dt is null or dt<b.date or amt<=0 or amt>b.total-b.paid then raise exception 'Invalid supplier payment or balance';end if;
 jid:=private.post_journal(cid,dt,'Supplier payment '||b.number,b.id::text,jsonb_build_array(jsonb_build_object('account','2000','debit',amt,'credit',0),jsonb_build_object('account','1000','debit',0,'credit',amt)));
 insert into public.supplier_payments values((a->>'key')::uuid,cid,b.id,dt,amt,jid);update public.supplier_bills set paid=paid+amt where id=b.id;
 elsif typ='deletePurchaseDraft' then
 if a->>'kind'='order' then delete from public.purchase_orders where company_id=cid and id=(a->>'id')::uuid and status='draft';else delete from public.supplier_bills where company_id=cid and id=(a->>'id')::uuid and status='draft';end if;
 if not found then raise exception 'Only draft purchases can be deleted';end if;
 else raise exception 'Unknown purchase action';end if;
end$$;
revoke all on function private.purchase_items(uuid,uuid,boolean),private.received(uuid,uuid,integer),private.purchase_command(uuid,jsonb,text) from public,anon,authenticated;
create function private.reconciliation_command(cid uuid,a jsonb) returns void language plpgsql set search_path='' as $$
declare typ text:=a->>'type';v jsonb;l jsonb;s public.bank_statements%rowtype;prev public.bank_statements%rowtype;bl public.bank_statement_lines%rowtype;
sid uuid;dt date;end_dt date;opening numeric;closing numeric;amt numeric;sum_amt numeric:=0;book numeric;v_adjustment numeric;baseline date;jid uuid;pos integer;matched_amt numeric;entry_date date;
begin
 if typ='importStatement' then
 v:=a->'statement';sid:=(v->>'id')::uuid;dt:=(v->>'from')::date;end_dt:=(v->>'to')::date;opening:=private.amount_value(v->>'opening',2,true);closing:=private.amount_value(v->>'closing',2,true);
 if dt is null or end_dt is null or end_dt<dt or length(trim(coalesce(v->>'name',''))) not between 1 and 160 or exists(select 1 from public.bank_statements where company_id=cid and not(to_date<dt or from_date>end_dt)) then raise exception 'Invalid or overlapping statement period';end if;
 if jsonb_typeof(a->'lines') is distinct from 'array' or jsonb_array_length(a->'lines') not between 1 and 500 then raise exception 'Import between 1 and 500 lines';end if;
 if exists(select 1 from public.bank_statements where company_id=cid and status='finalized' and to_date>=dt) then raise exception 'Statement precedes a finalized period';end if;
 insert into public.bank_statements(id,company_id,name,from_date,to_date,opening,closing) values(sid,cid,trim(v->>'name'),dt,end_dt,opening,closing);
 for l in select * from jsonb_array_elements(a->'lines') loop
 amt:=private.amount_value(l->>'amount',2,true);entry_date:=(l->>'date')::date;
 if amt=0 or entry_date is null or entry_date<dt or entry_date>end_dt or length(trim(coalesce(l->>'externalId',''))) not between 1 and 160 or length(trim(coalesce(l->>'description',''))) not between 1 and 500 then raise exception 'Invalid statement line';end if;
 insert into public.bank_statement_lines(id,company_id,statement_id,external_id,date,description,amount) values((l->>'id')::uuid,cid,sid,trim(l->>'externalId'),entry_date,trim(l->>'description'),amt);sum_amt:=sum_amt+amt;end loop;
 if opening+sum_amt<>closing then raise exception 'Opening plus transactions must equal closing balance';end if;
 elsif typ in ('matchStatement','unmatchStatement') then
 select * into bl from public.bank_statement_lines where company_id=cid and id=(a->>'id')::uuid;
 select * into s from public.bank_statements where company_id=cid and id=bl.statement_id and status='open';if not found then raise exception 'Only open statements can be changed';end if;
 if typ='unmatchStatement' then update public.bank_statement_lines set journal_id=null,position=null where id=bl.id;
 else
 if bl.journal_id is not null then raise exception 'Unmatch the line first';end if;jid:=(a->>'journalId')::uuid;pos:=(a->>'position')::integer;
 select min(from_date) into baseline from public.bank_statements where company_id=cid;
 select jl.debit-jl.credit,j.date into matched_amt,entry_date from public.journal_lines jl join public.journals j on j.id=jl.journal_id where jl.company_id=cid and jl.journal_id=jid and jl.position=pos and jl.account='1000';
 if not found or entry_date>s.to_date or entry_date<baseline or matched_amt<>bl.amount then raise exception 'Choose an equal signed cash-book entry within the reconciliation baseline';end if;
 update public.bank_statement_lines set journal_id=jid,position=pos where id=bl.id;end if;
 else
 select * into s from public.bank_statements where company_id=cid and id=(a->>'id')::uuid and status='open';if not found then raise exception 'Open statement not found';end if;
 if typ='deleteStatement' then
 if exists(select 1 from public.bank_statement_lines where statement_id=s.id and journal_id is not null) then raise exception 'Unmatch all lines before deleting';end if;delete from public.bank_statements where id=s.id;return;
 end if;
 if typ<>'finalizeStatement' then raise exception 'Unknown reconciliation action';end if;
 if exists(select 1 from public.bank_statements where company_id=cid and status='open' and from_date<s.from_date) then raise exception 'Finalize the earliest open statement first';end if;
 select * into prev from public.bank_statements where company_id=cid and status='finalized' order by to_date desc limit 1;
 if found then
 if prev.to_date+1<>s.from_date or prev.closing<>s.opening then raise exception 'Periods must be contiguous and opening must equal previous closing';end if;
 else
 select coalesce(sum(l.debit-l.credit),0) into book from public.journal_lines l join public.journals j on j.id=l.journal_id where l.company_id=cid and l.account='1000' and j.date<s.from_date;
 if book<>s.opening then raise exception 'First opening must equal cash-book balance before the start date';end if;end if;
 if exists(select 1 from public.bank_statement_lines where statement_id=s.id and journal_id is null) then raise exception 'Match every bank statement line first';end if;
 select min(from_date) into baseline from public.bank_statements where company_id=cid;
 select coalesce(sum(l.debit-l.credit),0) into book from public.journal_lines l join public.journals j on j.id=l.journal_id where l.company_id=cid and l.account='1000' and j.date<=s.to_date;
 select coalesce(sum(l.debit-l.credit),0) into v_adjustment from public.journal_lines l join public.journals j on j.id=l.journal_id where l.company_id=cid and l.account='1000' and j.date between baseline and s.to_date
 and not exists(select 1 from public.bank_statement_lines bank_line join public.bank_statements bs on bs.id=bank_line.statement_id where bank_line.company_id=cid and bank_line.journal_id=l.journal_id and bank_line.position=l.position and (bs.id=s.id or(bs.status='finalized' and bs.to_date<s.from_date)));
 if s.closing+v_adjustment<>book then raise exception 'Resolve the reconciliation difference first';end if;
 update public.bank_statements set status='finalized',book_balance=book,adjustment=v_adjustment,finalized_by=auth.uid(),finalized_at=now() where id=s.id;
 end if;
end$$;
revoke all on function private.reconciliation_command(uuid,jsonb) from public,anon,authenticated;
-- Finalized imports are permanent. New cash entries cannot change a reconciled period.
create function private.protect_statement() returns trigger language plpgsql set search_path='' as $$begin
 if TG_TABLE_NAME='bank_statements' then if old.status='finalized' then raise exception 'Finalized statements are immutable';end if;
 else if exists(select 1 from public.bank_statements where id=coalesce(new.statement_id,old.statement_id) and status='finalized') then raise exception 'Finalized statement lines are immutable';end if;end if;
 if TG_OP='DELETE' then return old;end if;return new;end$$;
create trigger protect_statement before update or delete on public.bank_statements for each row execute function private.protect_statement();
create trigger protect_statement_lines before insert or update or delete on public.bank_statement_lines for each row execute function private.protect_statement();
revoke all on function private.protect_statement() from public,anon,authenticated;
create or replace function private.post_journal(cid uuid,dt date,descr text,src text,ls jsonb,rev uuid default null) returns uuid language plpgsql set search_path='' as $$
declare jid uuid;l jsonb;pos integer:=0;d numeric;c numeric;
begin
 if dt is null or dt<=coalesce((select locked_through from public.companies where id=cid),'-infinity'::date) then raise exception 'Accounting period is locked or date is missing';end if;
 if jsonb_typeof(ls) is distinct from 'array' or jsonb_array_length(ls) not between 2 and 200 then raise exception 'Invalid journal line count';end if;
 if exists(select 1 from jsonb_array_elements(ls) x where x->>'account'='1000') and exists(select 1 from public.bank_statements where company_id=cid and status='finalized' and to_date>=dt) then raise exception 'Cash postings on or before finalized reconciliation are locked';end if;
 insert into public.journals(company_id,date,description,source,reversal_of,created_by) values(cid,dt,descr,src,rev,auth.uid()) returning id into jid;
 for l in select * from jsonb_array_elements(ls) loop
 d:=private.amount_value(l->>'debit');c:=private.amount_value(l->>'credit');insert into public.journal_lines values(cid,jid,pos,l->>'account',d,c);pos:=pos+1;end loop;return jid;
end$$;
-- Full customer credit notes and recorded cash refunds. No money is transferred.
alter table public.invoices add column credited numeric(20,2) not null default 0 check(credited=0 or credited=total);
create table public.customer_credits(id uuid primary key,company_id uuid not null,number text not null,invoice_id uuid not null,date date not null,reason text not null check(length(trim(reason)) between 1 and 1000),net numeric(20,2) not null,tax numeric(20,2) not null,total numeric(20,2) not null,refundable numeric(20,2) not null,refunded numeric(20,2) not null default 0,unique(company_id,id),unique(company_id,number),unique(company_id,invoice_id),foreign key(company_id,invoice_id) references public.invoices(company_id,id),check(net>0 and tax>=0 and total=net+tax and refundable>=0 and refunded>=0 and refunded<=refundable and total::text<>'NaN'));
create table public.customer_refunds(id uuid primary key,company_id uuid not null,credit_id uuid not null,date date not null,amount numeric(20,2) not null check(amount>0 and amount::text<>'NaN'),journal_id uuid not null,foreign key(company_id,credit_id) references public.customer_credits(company_id,id),foreign key(company_id,journal_id) references public.journals(company_id,id));
create index customer_refunds_company on public.customer_refunds(company_id,credit_id);
do $$declare t text;begin foreach t in array array['customer_credits','customer_refunds'] loop execute format('alter table public.%I enable row level security',t);execute format('revoke all on public.%I from anon,authenticated',t);execute format('grant select on public.%I to authenticated',t);execute format('create policy tenant_read on public.%I for select to authenticated using(private.has_member(company_id))',t);end loop;end$$;
create function private.customer_credit_command(cid uuid,a jsonb) returns void language plpgsql set search_path='' as $$
declare inv public.invoices%rowtype;c public.customer_credits%rowtype;dt date:=(a->>'date')::date;ls jsonb;jid uuid;amt numeric;seq bigint;reason_text text;
begin
 if dt is null then raise exception 'A date is required';end if;
 if a->>'type'='customerCredit' then
 select * into inv from public.invoices where company_id=cid and id=(a->>'invoiceId')::uuid and kind='invoice' and status='posted' and credited=0;
 reason_text:=trim(coalesce(a->>'reason',''));if not found or dt<inv.date or length(reason_text) not between 1 and 1000 then raise exception 'Choose a posted uncredited invoice, valid credit date and reason';end if;
 ls:=jsonb_build_array(jsonb_build_object('account','4000','debit',inv.net,'credit',0),jsonb_build_object('account','1100','debit',0,'credit',inv.total));
 if inv.tax>0 then ls:=ls||jsonb_build_array(jsonb_build_object('account','2100','debit',inv.tax,'credit',0));end if;
 if inv.paid>0 then ls:=ls||jsonb_build_array(jsonb_build_object('account','1100','debit',inv.paid,'credit',0),jsonb_build_object('account','2200','debit',0,'credit',inv.paid));end if;
 perform private.post_journal(cid,dt,'Full credit for '||inv.number,inv.id::text,ls);
 update public.companies set purchase_seq=purchase_seq+1 where id=cid returning purchase_seq into seq;
 insert into public.customer_credits(id,company_id,number,invoice_id,date,reason,net,tax,total,refundable) values((a->>'key')::uuid,cid,'CN-'||lpad(seq::text,4,'0'),inv.id,dt,reason_text,inv.net,inv.tax,inv.total,inv.paid);
 update public.invoices set credited=total where id=inv.id;
 else
 select * into c from public.customer_credits where company_id=cid and id=(a->>'id')::uuid;amt:=private.amount_value(a->>'amount');if not found or dt<c.date or amt<=0 or amt>c.refundable-c.refunded then raise exception 'Invalid customer refund, date or balance';end if;
 jid:=private.post_journal(cid,dt,'Customer refund '||c.number,c.invoice_id::text,jsonb_build_array(jsonb_build_object('account','2200','debit',amt,'credit',0),jsonb_build_object('account','1000','debit',0,'credit',amt)));
 insert into public.customer_refunds values((a->>'key')::uuid,cid,c.id,dt,amt,jid);update public.customer_credits set refunded=refunded+amt where id=c.id;
 end if;
end$$;
revoke all on function private.customer_credit_command(uuid,jsonb) from public,anon,authenticated;

create function private.document_settings(v jsonb) returns jsonb language plpgsql set search_path='' as $$
declare k text;result jsonb:='{}';val text;lim integer;
begin
 if coalesce(v->>'template','') not in ('spacious','business') then raise exception 'Choose a supported template';end if;result:=jsonb_build_object('template',v->>'template');
 foreach k in array array['address','phone','email','website','taxNumber','paymentDetails','terms','logo'] loop
 val:=trim(coalesce(v->>k,''));lim:=case when k='logo' then 360000 when k in ('terms','paymentDetails') then 2000 when k='address' then 600 else 200 end;
 if length(val)>lim or (k='logo' and val<>'' and val !~ '^data:image/(png|jpeg);base64,[A-Za-z0-9+/=]+$') then raise exception 'Invalid document setting: %',k;end if;result:=result||jsonb_build_object(k,val);end loop;return result;
end$$;
alter function private.run_command(uuid,jsonb) rename to run_command_v1;
revoke all on function private.run_command_v1(uuid,jsonb),private.document_settings(jsonb) from public,anon,authenticated;
create function private.run_command(cid uuid,a jsonb) returns void language plpgsql security definer set search_path='' as $$
declare r text;typ text:=a->>'type';k uuid:=(a->>'key')::uuid;v jsonb;inv_details jsonb;docs jsonb;keyname text;val text;iid uuid;c public.contacts%rowtype;comp public.companies%rowtype;
begin
 if auth.uid() is null then raise exception 'Authentication required';end if;r:=private.member_role(cid);if r is null or r='auditor' then raise exception 'Insufficient permissions';end if;
 if jsonb_typeof(a) is distinct from 'object' or k is null then raise exception 'A request key is required';end if;
 perform pg_advisory_xact_lock(hashtextextended(cid::text,0));
 if exists(select 1 from public.commands where company_id=cid and key=k) then
 if exists(select 1 from public.commands where company_id=cid and key=k and actor=auth.uid() and payload=a) then return;end if;raise exception 'Idempotency key already used for a different request';end if;
 if typ in ('approveOrder','postBill','supplierPayment','matchStatement','unmatchStatement','finalizeStatement','deleteStatement','importStatement','customerCredit','customerRefund') and r not in ('owner','accountant') then raise exception 'Accountant approval required';end if;
 if typ in ('customerCredit','customerRefund') then perform private.customer_credit_command(cid,a);
 elsif typ in ('purchaseOrder','approveOrder','receiveOrder','billDraft','postBill','supplierPayment','deletePurchaseDraft') then perform private.purchase_command(cid,a,r);
 elsif typ in ('importStatement','matchStatement','unmatchStatement','finalizeStatement','deleteStatement') then perform private.reconciliation_command(cid,a);
 elsif typ='documentSettings' then
 if r<>'owner' then raise exception 'Owner permission required';end if;docs:=private.document_settings(a->'settings');update public.companies set document_settings=docs where id=cid;
 else
 if typ='contact' then
 v:=a->'contact';select * into c from public.contacts where company_id=cid and id=(v->>'id')::uuid;
 if found and c.kind<>v->>'kind' and (exists(select 1 from public.invoices where contact_id=c.id) or exists(select 1 from public.purchase_orders where supplier_id=c.id) or exists(select 1 from public.supplier_bills where supplier_id=c.id)) then raise exception 'Contact type cannot change after use';end if;
 end if;
 if typ='invoice' then perform private.item_totals(a->'invoice'->'items');end if;
 if typ='payment' and exists(select 1 from public.invoices where company_id=cid and id=(a->>'id')::uuid and credited>0) then raise exception 'Invoice has been credited';end if;
 if typ='journal' and exists(select 1 from jsonb_array_elements(a->'lines') x where x->>'account' in ('1200','2200')) then raise exception 'Use supplier bills for input tax control';end if;
 if typ='reverse' and exists(select 1 from public.journals j join public.supplier_bills b on b.id::text=j.source where j.company_id=cid and j.id=(a->>'id')::uuid) then raise exception 'Supplier transactions require source-document corrections';end if;
 perform private.run_command_v1(cid,a);
 if typ='contact' then update public.contacts set address=trim(coalesce(v->>'address','')),delivery_address=trim(coalesce(v->>'deliveryAddress','')),tax_number=trim(coalesce(v->>'taxNumber','')) where company_id=cid and id=(v->>'id')::uuid;
 elsif typ in ('invoice','convert') then
 select * into comp from public.companies where id=cid;
 if typ='invoice' then iid:=(a->'invoice'->>'id')::uuid;v:=coalesce(a->'invoice'->'details','{}');
 else select id into iid from public.invoices where company_id=cid and number='INV-'||lpad(comp.doc_seq::text,4,'0');select details into v from public.invoices where company_id=cid and id=(a->>'id')::uuid;end if;
 select co.* into c from public.contacts co join public.invoices i on i.contact_id=co.id where i.id=iid;
 docs:=private.document_settings(jsonb_build_object('template','spacious')||comp.document_settings);
 inv_details:=jsonb_build_object('template',coalesce(v->>'template',docs->>'template'),'customerName',c.name,'customerTaxNumber',c.tax_number,'issuer',docs||jsonb_build_object('name',comp.name));
 if inv_details->>'template' not in ('spacious','business') then raise exception 'Invalid invoice template';end if;
 foreach keyname in array array['billingAddress','shippingAddress','customerReference','poNumber','salesperson','shipDate','shipVia','fob','terms','notes'] loop
 val:=trim(coalesce(nullif(v->>keyname,''),case when keyname='billingAddress' then c.address when keyname='shippingAddress' then c.delivery_address when keyname='terms' then docs->>'terms' else '' end));
 if length(val)>(case when keyname in ('terms','notes') then 2000 when keyname in ('billingAddress','shippingAddress') then 600 else 160 end) then raise exception 'Invoice detail too long: %',keyname;end if;inv_details:=inv_details||jsonb_build_object(keyname,val);end loop;
 update public.invoices set details=inv_details where id=iid; -- qualified below to avoid variable/column ambiguity
 end if;return;
 end if;
 insert into public.commands(company_id,key,payload,actor) values(cid,k,a,auth.uid());insert into public.audit_logs(company_id,actor,action,source) values(cid,auth.uid(),typ,coalesce(a->>'id',a->'order'->>'id',a->'bill'->>'id',a->'statement'->>'id',a->'receipt'->>'id',k::text));
end$$;
revoke all on function private.run_command(uuid,jsonb) from public,anon;
grant execute on function private.run_command(uuid,jsonb) to authenticated;
create or replace function public.app_command(cid uuid,a jsonb) returns void language sql security invoker set search_path='' as $$select private.run_command(cid,a)$$;
-- Keep the existing snapshot contract and add the new normalized document arrays.
alter function public.books_snapshot(uuid) set schema private;
alter function private.books_snapshot(uuid) rename to books_snapshot_v1;
revoke all on function private.books_snapshot_v1(uuid) from public,anon;
grant execute on function private.books_snapshot_v1(uuid) to authenticated;
create function public.books_snapshot(cid uuid) returns jsonb language plpgsql security invoker set search_path='' as $$
declare result jsonb;extra jsonb;
begin
 result:=private.books_snapshot_v1(cid);
 select jsonb_build_object('schemaVersion',2,'purchaseSequence',c.purchase_seq,'company',(result->'company')||jsonb_build_object('documents',c.document_settings),
 'contacts',coalesce((select jsonb_agg(jsonb_build_object('id',id,'name',name,'email',email,'kind',kind,'terms',terms,'address',address,'deliveryAddress',delivery_address,'taxNumber',tax_number)) from public.contacts where company_id=cid),'[]'),
 'invoices',coalesce((select jsonb_agg(x||jsonb_build_object('details',i.details,'credited',i.credited::text)) from jsonb_array_elements(result->'invoices') x join public.invoices i on i.id=(x->>'id')::uuid where i.company_id=cid),'[]'),
 'purchaseOrders',coalesce((select jsonb_agg(jsonb_build_object('id',o.id,'number',o.number,'supplierId',o.supplier_id,'date',o.date,'expected',o.expected,'reference',o.reference,'account',o.account,'status',o.status,'net',o.net::text,'tax',o.tax::text,'total',o.total::text,'createdBy',o.created_by,'items',private.purchase_items(cid,o.id)) order by o.number) from public.purchase_orders o where company_id=cid),'[]'),
 'receipts',coalesce((select jsonb_agg(jsonb_build_object('id',r.id,'orderId',r.order_id,'date',r.date,'reference',r.reference,'items',(select jsonb_agg(jsonb_build_object('position',position,'quantity',quantity::text) order by position) from public.goods_receipt_items where receipt_id=r.id))) from public.goods_receipts r where company_id=cid),'[]'),
 'bills',coalesce((select jsonb_agg(jsonb_build_object('id',b.id,'number',b.number,'supplierId',b.supplier_id,'orderId',b.order_id,'date',b.date,'due',b.due,'reference',b.reference,'account',b.account,'recoverTax',b.recover_tax,'status',b.status,'net',b.net::text,'tax',b.tax::text,'total',b.total::text,'paid',b.paid::text,'createdBy',b.created_by,'items',private.purchase_items(cid,b.id,true)) order by b.number) from public.supplier_bills b where company_id=cid),'[]'),
 'customerCredits',coalesce((select jsonb_agg(jsonb_build_object('id',id,'number',number,'invoiceId',invoice_id,'date',date,'reason',reason,'net',net::text,'tax',tax::text,'total',total::text,'refundable',refundable::text,'refunded',refunded::text)) from public.customer_credits where company_id=cid),'[]'),
 'supplierPayments',coalesce((select jsonb_agg(jsonb_build_object('id',id,'billId',bill_id,'date',date,'amount',amount::text,'journalId',journal_id)) from public.supplier_payments where company_id=cid),'[]'),
 'statements',coalesce((select jsonb_agg(jsonb_build_object('id',id,'name',name,'from',from_date,'to',to_date,'opening',opening::text,'closing',closing::text,'status',status) order by from_date) from public.bank_statements where company_id=cid),'[]'),
 'statementLines',coalesce((select jsonb_agg(jsonb_build_object('id',id,'statementId',statement_id,'externalId',external_id,'date',date,'description',description,'amount',amount::text,'journalId',journal_id,'position',position)) from public.bank_statement_lines where company_id=cid),'[]')) into extra from public.companies c where id=cid;
 return result||extra;
end$$;
revoke all on function public.books_snapshot(uuid) from public,anon;
grant execute on function public.books_snapshot(uuid) to authenticated;
grant execute on function private.purchase_items(uuid,uuid,boolean) to authenticated;
