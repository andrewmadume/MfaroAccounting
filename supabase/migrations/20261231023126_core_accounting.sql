-- Core v0.1. All financial writes use app_command; clients cannot write ledger tables.
create schema if not exists private;
revoke all on schema private from public;
grant usage on schema private to authenticated;
create table public.companies (
 id uuid primary key default gen_random_uuid(), name text not null check(length(name) between 1 and 160),
 currency text not null check(currency in ('ZAR','USD','BWP','EUR','GBP')),
 country text not null, year_start date not null, locked_through date,
 modules text[] not null default array['Sales','Customers','Suppliers','Expenses','Banking','Accounting','Reports'],
 doc_seq bigint not null default 0, created_at timestamptz not null default now()
);
create table public.memberships (
 company_id uuid references public.companies on delete cascade,
 user_id uuid not null references auth.users, role text not null check(role in ('owner','accountant','clerk','auditor')),
 primary key(company_id,user_id)
);
create index memberships_user on public.memberships(user_id);
create function private.has_member(cid uuid) returns boolean language sql stable security definer set search_path='' as $$
 select auth.uid() is not null and exists(select 1 from public.memberships where company_id=cid and user_id=auth.uid())
$$;
create function private.member_role(cid uuid) returns text language sql stable security definer set search_path='' as $$
 select role from public.memberships where company_id=cid and user_id=auth.uid() and auth.uid() is not null
$$;
create table public.accounts (
 company_id uuid references public.companies, code text not null, name text not null,
 type text not null check(type in ('asset','liability','equity','income','expense')), primary key(company_id,code)
);
create table public.contacts (
 id uuid primary key, company_id uuid not null references public.companies,
 name text not null check(length(name) between 1 and 160), email text not null default '',
 kind text not null check(kind in ('customer','supplier')), terms integer not null default 30 check(terms between 0 and 365),
 unique(company_id,id)
);
create index contacts_company on public.contacts(company_id);
create table public.invoices (
 id uuid primary key, company_id uuid not null references public.companies, number text not null,
 contact_id uuid not null, date date not null, due date not null check(due>=date),
 kind text not null check(kind in ('invoice','quotation')), status text not null default 'draft' check(status in ('draft','posted','void')),
 net numeric(20,2) not null check(net>0), tax numeric(20,2) not null check(tax>=0), total numeric(20,2) not null check(total=net+tax),
 paid numeric(20,2) not null default 0 check(paid>=0 and paid<=total),
 created_by uuid not null references auth.users, unique(company_id,number),unique(company_id,id),
 foreign key(company_id,contact_id) references public.contacts(company_id,id)
);
create index invoices_company_date on public.invoices(company_id,date);
create table public.invoice_items (
 company_id uuid not null, invoice_id uuid not null, position integer not null,
 description text not null check(length(description) between 1 and 1000), quantity numeric(20,6) not null check(quantity>0),
 price numeric(20,6) not null check(price>0), tax numeric(8,4) not null check(tax between 0 and 100),
 primary key(invoice_id,position), foreign key(company_id,invoice_id) references public.invoices(company_id,id) on delete cascade
);
create table public.expenses (
 id uuid primary key, company_id uuid not null references public.companies, description text not null check(length(description) between 1 and 1000),
 date date not null, amount numeric(20,2) not null check(amount>0), account text not null,
 foreign key(company_id,account) references public.accounts(company_id,code)
);
create index expenses_company on public.expenses(company_id);
create table public.journals (
 id uuid primary key default gen_random_uuid(), company_id uuid not null references public.companies,
 date date not null, description text not null, source text not null, reversal_of uuid unique,
 created_by uuid not null references auth.users, created_at timestamptz not null default now(),
 unique(company_id,id), foreign key(company_id,reversal_of) references public.journals(company_id,id)
);
create index journals_company_date on public.journals(company_id,date);
create table public.journal_lines (
 company_id uuid not null, journal_id uuid not null, position integer not null,
 account text not null, debit numeric(20,2) not null default 0, credit numeric(20,2) not null default 0,
 primary key(journal_id,position), foreign key(company_id,journal_id) references public.journals(company_id,id),
 foreign key(company_id,account) references public.accounts(company_id,code),
 check((debit>0 and credit=0) or (credit>0 and debit=0))
);
create index journal_lines_account on public.journal_lines(company_id,account);
create table public.payments (
 id uuid primary key, company_id uuid not null, invoice_id uuid not null, date date not null,
 amount numeric(20,2) not null check(amount>0), journal_id uuid not null,
 foreign key(company_id,invoice_id) references public.invoices(company_id,id),
 foreign key(company_id,journal_id) references public.journals(company_id,id)
);
create index payments_company on public.payments(company_id);
create table public.commands (
 company_id uuid references public.companies, key uuid not null, payload jsonb not null,
 actor uuid not null references auth.users, created_at timestamptz not null default now(), primary key(company_id,key)
);
create table public.audit_logs (
 id bigint generated always as identity primary key, company_id uuid references public.companies,
 actor uuid not null references auth.users, action text not null, source text,
 created_at timestamptz not null default now()
);
create index audit_logs_company on public.audit_logs(company_id,created_at);
-- Every journal is checked at transaction commit, after its lines have been inserted.
create function private.check_journal() returns trigger language plpgsql security definer set search_path='' as $$
 declare jid uuid; n integer; d numeric; c numeric;
 begin
 if TG_TABLE_NAME='journals' then jid:=new.id;else jid:=new.journal_id;end if;
 select count(*),coalesce(sum(debit),0),coalesce(sum(credit),0) into n,d,c from public.journal_lines where journal_id=jid;
 if n<2 or n>200 or d<>c then raise exception 'Unbalanced journal'; end if;return null;
 end $$;
create constraint trigger balance_header after insert on public.journals deferrable initially deferred for each row execute function private.check_journal();
create constraint trigger balance_lines after insert on public.journal_lines deferrable initially deferred for each row execute function private.check_journal();
create function private.immutable() returns trigger language plpgsql set search_path='' as $$ begin raise exception 'Posted ledger records are immutable; use a reversal';end $$;
create trigger immutable_journals before update or delete on public.journals for each row execute function private.immutable();
create trigger immutable_lines before update or delete on public.journal_lines for each row execute function private.immutable();
-- RLS and explicit grants: no anonymous access and no direct financial table mutations.
do $$ declare t text; begin
 foreach t in array array['companies','memberships','accounts','contacts','invoices','invoice_items','expenses','journals','journal_lines','payments','commands','audit_logs'] loop
 execute format('alter table public.%I enable row level security',t);
 execute format('revoke all on public.%I from anon, authenticated',t);
 if t='companies' then
 execute format('create policy tenant_read on public.%I for select to authenticated using (private.has_member(id))',t);
 else
 execute format('create policy tenant_read on public.%I for select to authenticated using (private.has_member(company_id))',t);
 end if;
 if t<>'commands' then execute format('grant select on public.%I to authenticated',t);end if;
 end loop;
end $$;
create function public.create_company(p_name text,p_currency text,p_country text,p_year_start date) returns uuid
 language plpgsql security definer set search_path='' as $$
 declare cid uuid;
 begin
 if auth.uid() is null then raise exception 'Authentication required';end if;
 if (select count(*) from public.memberships where user_id=auth.uid() and role='owner')>=5 then raise exception 'Company limit reached';end if;
 insert into public.companies(name,currency,country,year_start) values(trim(p_name),p_currency,p_country,p_year_start) returning id into cid;
 insert into public.memberships values(cid,auth.uid(),'owner');
 insert into public.accounts(company_id,code,name,type) select cid,* from (values
 ('1000','Bank & cash','asset'),('1100','Accounts receivable','asset'),('1500','Equipment','asset'),
 ('2000','Accounts payable','liability'),('2100','Tax payable','liability'),('3000','Owner’s equity','equity'),
 ('4000','Sales revenue','income'),('5000','Cost of sales','expense'),('6100','Operating expenses','expense'),
 ('6200','Salaries & wages','expense'),('6300','Rent & utilities','expense')) a;
 return cid;
 end $$;
-- Intentionally privileged bootstrap entry point; no caller-selected owner or membership writes.
revoke all on function public.create_company(text,text,text,date) from public,anon;
grant execute on function public.create_company(text,text,text,date) to authenticated;
create function public.books_snapshot(cid uuid) returns jsonb language plpgsql security invoker set search_path='' as $$
 declare result jsonb;
 begin
 if not private.has_member(cid) then raise exception 'Company access denied';end if;
 select jsonb_build_object('company',jsonb_build_object('id',c.id,'name',c.name,'currency',c.currency,'country',c.country,'yearStart',c.year_start,'lockedThrough',coalesce(c.locked_through::text,''),'modules',c.modules),
 'contacts',coalesce((select jsonb_agg(jsonb_build_object('id',id,'name',name,'email',email,'kind',kind,'terms',terms)) from public.contacts where company_id=cid),'[]'),
 'invoices',coalesce((select jsonb_agg(jsonb_build_object('id',i.id,'number',i.number,'contactId',i.contact_id,'date',i.date,'due',i.due,'kind',i.kind,'status',i.status,'net',i.net::text,'tax',i.tax::text,'total',i.total::text,'paid',i.paid::text,'items',coalesce((select jsonb_agg(jsonb_build_object('description',description,'quantity',quantity::text,'price',price::text,'tax',tax::text) order by position) from public.invoice_items where invoice_id=i.id),'[]')) order by i.number) from public.invoices i where company_id=cid),'[]'),
 'expenses',coalesce((select jsonb_agg(jsonb_build_object('id',id,'date',date,'description',description,'amount',amount::text,'account',account)) from public.expenses where company_id=cid),'[]'),
 'journals',coalesce((select jsonb_agg(jsonb_build_object('id',j.id,'date',j.date,'description',j.description,'source',j.source,'reversalOf',j.reversal_of,'lines',(select jsonb_agg(jsonb_build_object('account',account,'debit',debit::text,'credit',credit::text) order by position) from public.journal_lines where journal_id=j.id)) order by j.created_at) from public.journals j where company_id=cid),'[]'), 'keys','[]'::jsonb)
 into result from public.companies c where id=cid;
 return result;
 end $$;
revoke all on function public.books_snapshot(uuid) from public,anon;
grant execute on function public.books_snapshot(uuid) to authenticated;
create function private.post_journal(cid uuid,dt date,descr text,src text,ls jsonb,rev uuid default null) returns uuid
 language plpgsql set search_path='' as $$
 declare jid uuid; l jsonb; pos integer:=0;
 begin
 if dt is null or dt<=coalesce((select locked_through from public.companies where id=cid),'-infinity'::date) then raise exception 'Accounting period is locked or date is missing';end if;
 if jsonb_array_length(ls)<2 or jsonb_array_length(ls)>200 then raise exception 'Invalid journal line count';end if;
 insert into public.journals(company_id,date,description,source,reversal_of,created_by) values(cid,dt,descr,src,rev,auth.uid()) returning id into jid;
 for l in select * from jsonb_array_elements(ls) loop
 if (l->>'debit')::numeric<>round((l->>'debit')::numeric,2) or (l->>'credit')::numeric<>round((l->>'credit')::numeric,2) then raise exception 'Amounts must have two decimal places';end if;
 insert into public.journal_lines values(cid,jid,pos,l->>'account',(l->>'debit')::numeric,(l->>'credit')::numeric);pos:=pos+1;
 end loop;
 return jid;
 end $$;
revoke all on function private.post_journal(uuid,date,text,text,jsonb,uuid) from public,anon,authenticated;
create function private.run_command(cid uuid,a jsonb) returns void language plpgsql security definer set search_path='' as $$
 declare r text; typ text:=a->>'type'; k uuid:=(a->>'key')::uuid; dt date:=coalesce((a->>'date')::date,current_date);
 v jsonb; l jsonb; ls jsonb; inv public.invoices%rowtype; j public.journals%rowtype;
 iid uuid; jid uuid; net numeric:=0; tax numeric:=0; n integer:=0; seq bigint; amt numeric; val numeric; old public.companies%rowtype;
 begin
 if auth.uid() is null then raise exception 'Authentication required';end if;
 r:=private.member_role(cid);if r is null or r='auditor' then raise exception 'Insufficient permissions';end if;
 -- Serialise tenant mutations, including period locks and numbering, inside this transaction.
 perform pg_advisory_xact_lock(hashtextextended(cid::text,0));
 if exists(select 1 from public.commands where company_id=cid and key=k) then
 if exists(select 1 from public.commands where company_id=cid and key=k and payload=a and actor=auth.uid()) then return;end if;
 raise exception 'Idempotency key already used for a different request';end if;
 if typ in ('issue','payment','expense','journal','reverse') and r not in ('owner','accountant') then raise exception 'Accountant approval required';end if;
 if typ='contact' then
 v:=a->'contact';
 insert into public.contacts(id,company_id,name,email,kind,terms) values((v->>'id')::uuid,cid,trim(v->>'name'),coalesce(v->>'email',''),v->>'kind',(v->>'terms')::integer)
 on conflict(id) do update set name=excluded.name,email=excluded.email,kind=excluded.kind,terms=excluded.terms where contacts.company_id=cid;
 if not found then raise exception 'Contact access denied';end if;
 elsif typ='deleteContact' then
 delete from public.contacts where id=(a->>'id')::uuid and company_id=cid;
 elsif typ='invoice' or typ='convert' then
 if typ='convert' then
 select * into inv from public.invoices where id=(a->>'id')::uuid and company_id=cid and kind='quotation';if not found then raise exception 'Quotation not found';end if;
 v:=jsonb_build_object('id',gen_random_uuid(),'contactId',inv.contact_id,'date',inv.date,'due',inv.due,'kind','invoice','items',(select jsonb_agg(jsonb_build_object('description',description,'quantity',quantity::text,'price',price::text,'tax',tax::text) order by position) from public.invoice_items where invoice_id=inv.id));
 else v:=a->'invoice';end if;
 if not exists(select 1 from public.contacts where id=(v->>'contactId')::uuid and company_id=cid and kind='customer') then raise exception 'Customer not found';end if;
 if jsonb_array_length(v->'items') not between 1 and 200 then raise exception 'Add between 1 and 200 lines';end if;
 for l in select * from jsonb_array_elements(v->'items') loop
 if (l->>'quantity')::numeric<=0 or (l->>'price')::numeric<=0 or (l->>'tax')::numeric not between 0 and 100 then raise exception 'Invalid item values';end if;
 val:=round((l->>'quantity')::numeric*(l->>'price')::numeric,2);net:=net+val;tax:=tax+round(val*(l->>'tax')::numeric/100,2);
 end loop;
 update public.companies set doc_seq=doc_seq+1 where id=cid returning doc_seq into seq;
 iid:=(v->>'id')::uuid;
 insert into public.invoices(id,company_id,number,contact_id,date,due,kind,net,tax,total,created_by) values(iid,cid,case when v->>'kind'='quotation' then 'QUO-' else 'INV-' end||lpad(seq::text,4,'0'),(v->>'contactId')::uuid,(v->>'date')::date,(v->>'due')::date,v->>'kind',net,tax,net+tax,auth.uid());
 for l in select * from jsonb_array_elements(v->'items') loop
 insert into public.invoice_items values(cid,iid,n,trim(l->>'description'),(l->>'quantity')::numeric,(l->>'price')::numeric,(l->>'tax')::numeric);n:=n+1;end loop;
 elsif typ='deleteDraft' then
 delete from public.invoices where id=(a->>'id')::uuid and company_id=cid and status='draft';if not found then raise exception 'Only drafts can be deleted';end if;
 elsif typ='issue' then
 select * into inv from public.invoices where id=(a->>'id')::uuid and company_id=cid for update;
 if not found or inv.status<>'draft' or inv.kind<>'invoice' then raise exception 'Draft invoice not found';end if;
 if r<>'owner' and inv.created_by=auth.uid() then raise exception 'A different accountant must approve this invoice';end if;
 if inv.date<>dt then raise exception 'Posting date must match invoice date';end if;
 ls:=jsonb_build_array(jsonb_build_object('account','1100','debit',inv.total,'credit',0),jsonb_build_object('account','4000','debit',0,'credit',inv.net));
 if inv.tax>0 then ls:=ls||jsonb_build_array(jsonb_build_object('account','2100','debit',0,'credit',inv.tax));end if;
 perform private.post_journal(cid,dt,'Invoice '||inv.number,inv.id::text,ls);
 update public.invoices set status='posted' where id=inv.id;
 elsif typ='payment' then
 select * into inv from public.invoices where id=(a->>'id')::uuid and company_id=cid for update;
 amt:=(a->>'amount')::numeric;
 if not found or inv.status<>'posted' or amt<=0 or amt<>round(amt,2) or amt>inv.total-inv.paid or dt<inv.date then raise exception 'Invalid payment or invoice';end if;
 jid:=private.post_journal(cid,dt,'Payment · '||inv.number,inv.id::text,jsonb_build_array(jsonb_build_object('account','1000','debit',amt,'credit',0),jsonb_build_object('account','1100','debit',0,'credit',amt)));
 insert into public.payments values(k,cid,inv.id,dt,amt,jid);
 update public.invoices set paid=paid+amt where id=inv.id;
 elsif typ='expense' then
 v:=a->'expense';amt:=(v->>'amount')::numeric;
 if amt<=0 or amt<>round(amt,2) or (v->>'date')::date<>dt or not exists(select 1 from public.accounts where company_id=cid and code=v->>'account' and type='expense') then raise exception 'Invalid expense';end if;
 insert into public.expenses values((v->>'id')::uuid,cid,trim(v->>'description'),dt,amt,v->>'account');
 perform private.post_journal(cid,dt,v->>'description',v->>'id',jsonb_build_array(jsonb_build_object('account',v->>'account','debit',amt,'credit',0),jsonb_build_object('account','1000','debit',0,'credit',amt)));
 elsif typ='journal' then
 if length(trim(coalesce(a->>'description','')))=0 then raise exception 'Description is required';end if;
 if exists(select 1 from jsonb_array_elements(a->'lines') as items(item) where items.item->>'account' in ('1100','2000','2100','4000')) then raise exception 'Use source documents for control and sales accounts';end if;
 perform private.post_journal(cid,dt,a->>'description',k::text,a->'lines');
 elsif typ='reverse' then
 select * into j from public.journals where company_id=cid and id=(a->>'id')::uuid;
 if not found or j.reversal_of is not null or exists(select 1 from public.journals where reversal_of=j.id) or dt<j.date then raise exception 'Invalid reversal';end if;
 if exists(select 1 from public.invoices where id::text=j.source) then raise exception 'Invoice corrections require the future credit-note workflow';end if;
 select jsonb_agg(jsonb_build_object('account',account,'debit',credit,'credit',debit) order by position) into ls from public.journal_lines where journal_id=j.id;
 perform private.post_journal(cid,dt,'Reversal · '||j.description,j.source,ls,j.id);
 elsif typ='settings' then
 if r<>'owner' then raise exception 'Owner permission required';end if;
 v:=a->'company';select * into old from public.companies where id=cid;
 if v->>'currency'<>old.currency and exists(select 1 from public.journals where company_id=cid) then raise exception 'Currency cannot change after posting';end if;
 if old.locked_through is not null and (nullif(v->>'lockedThrough','') is null or (v->>'lockedThrough')::date<old.locked_through) then raise exception 'Reopening periods is not supported';end if;
 update public.companies set name=trim(v->>'name'),currency=v->>'currency',country=v->>'country',year_start=(v->>'yearStart')::date,locked_through=nullif(v->>'lockedThrough','')::date,modules=array(select jsonb_array_elements_text(v->'modules')) where id=cid;
 else raise exception 'Unsupported operation';end if;
 insert into public.commands values(cid,k,a,auth.uid(),now());
 insert into public.audit_logs(company_id,actor,action,source) values(cid,auth.uid(),typ,coalesce(a->>'id',k::text));
 end $$;
revoke all on function private.run_command(uuid,jsonb) from public,anon;
grant execute on function private.run_command(uuid,jsonb) to authenticated;
create function public.app_command(cid uuid,a jsonb) returns void language sql security invoker set search_path='' as $$ select private.run_command(cid,a) $$;
revoke all on function public.app_command(uuid,jsonb) from public,anon;
grant execute on function public.app_command(uuid,jsonb) to authenticated;
revoke all on function private.has_member(uuid),private.member_role(uuid),private.check_journal(),private.immutable() from public,anon;
grant execute on function private.has_member(uuid),private.member_role(uuid) to authenticated;


