import type {CustomerCredit,DocumentSettings,InvoiceDetails,PurchaseOrder,GoodsReceipt,SupplierBill,SupplierPayment,BankStatement,StatementLine} from './models';
import Decimal from 'decimal.js';
Decimal.set({ precision: 36, rounding: Decimal.ROUND_HALF_UP });
export type Contact={id:string;name:string;email:string;kind:'customer'|'supplier';terms:number;address?:string;deliveryAddress?:string;taxNumber?:string};
export type Item={description:string;quantity:string;price:string;tax:string;sku?:string};
export type Invoice={id:string;number:string;contactId:string;date:string;due:string;kind:'invoice'|'quotation';status:'draft'|'posted'|'void';items:Item[];total:string;tax:string;net:string;paid:string;credited?:string;details?:InvoiceDetails};
export type Expense={id:string;description:string;date:string;amount:string;account:string};
export type Line={account:string;debit:string;credit:string};
export type Journal={id:string;date:string;description:string;source:string;lines:Line[];reversalOf?:string};
export type Company={id:string;name:string;currency:string;country:string;yearStart:string;lockedThrough:string;modules:string[];requireMfa?:boolean;documents?:DocumentSettings};
export type Books={company:Company;contacts:Contact[];invoices:Invoice[];expenses:Expense[];journals:Journal[];keys:string[];securityVersion?:number;expenseRequests?:ExpenseRequest[];schemaVersion?:number;customerCredits?:CustomerCredit[];purchaseSequence?:number;purchaseOrders?:PurchaseOrder[];receipts?:GoodsReceipt[];bills?:SupplierBill[];supplierPayments?:SupplierPayment[];statements?:BankStatement[];statementLines?:StatementLine[];commandPayloads?:Record<string,string>};
export type Action={type:string;key:string;[key:string]:unknown};
export const accounts:Record<string,{name:string;type:string}>={
 '1000':{name:'Bank & cash',type:'asset'},'1100':{name:'Accounts receivable',type:'asset'},
 '2200':{name:'Customer credits payable',type:'liability'},'1200':{name:'Input tax receivable',type:'asset'},'1500':{name:'Equipment',type:'asset'},'2000':{name:'Accounts payable',type:'liability'},
 '2100':{name:'Tax payable',type:'liability'},'3000':{name:'Owner’s equity',type:'equity'},
 '4000':{name:'Sales revenue',type:'income'},'5000':{name:'Cost of sales',type:'expense'},
 '6100':{name:'Operating expenses',type:'expense'},'6200':{name:'Salaries & wages',type:'expense'},'6300':{name:'Rent & utilities',type:'expense'}
};
export const today=()=>new Date().toISOString().slice(0,10);
export const id=()=>crypto.randomUUID();
export function money(value:Decimal.Value){return new Decimal(value).toDecimalPlaces(2).toFixed(2)}
export function positive(value:unknown,label='Amount'){
 const d=new Decimal(String(value)); if(!d.isFinite()||d.lte(0)||d.gt('999999999999'))throw new Error(`${label} must be positive and within the supported limit.`);return d;
}
export function totals(items:Item[]){
 if(!items.length||items.length>200)throw new Error('Add between 1 and 200 line items.');
 let net=new Decimal(0),tax=new Decimal(0);
 for(const item of items){if(!item.description.trim())throw new Error('Every line needs a description.');const rate=new Decimal(item.tax);if(!rate.isFinite()||rate.lt(0)||rate.gt(100))throw new Error('Tax rate must be between 0 and 100.');const line=positive(item.quantity,'Quantity').mul(positive(item.price,'Unit price')).toDecimalPlaces(2);net=net.add(line);tax=tax.add(line.mul(rate).div(100).toDecimalPlaces(2));}
 return {net:money(net),tax:money(tax),total:money(net.add(tax))};
}
export function assertBalanced(lines:Line[]){
 if(lines.length<2||lines.length>200)throw new Error('A journal requires between 2 and 200 lines.');
 let debit=new Decimal(0),credit=new Decimal(0);
 for(const l of lines){if(!accounts[l.account])throw new Error('Unknown account.');const d=new Decimal(l.debit),c=new Decimal(l.credit);if(!d.isFinite()||!c.isFinite()||d.lt(0)||c.lt(0)||!d.eq(money(d))||!c.eq(money(c))||(d.gt(0)===c.gt(0)))throw new Error('Use one positive debit or credit per line, with two decimal places.');debit=debit.add(d);credit=credit.add(c);}
 if(!debit.eq(credit))throw new Error('Journal debits must equal credits.');return money(debit);
}
export function balance(books:Books,account:string,from='',to='9999-12-31'){
 return money(books.journals.filter(j=>j.date>=from&&j.date<=to).flatMap(j=>j.lines).filter(l=>l.account===account).reduce((a,l)=>a.add(l.debit).sub(l.credit),new Decimal(0)));
}
export function reduceBooks(input:Books,a:Action):Books{
 if(input.keys.includes(a.key))return input;
 const b=structuredClone(input);const date=String(a.date||today());
 const post=(description:string,source:string,lines:Line[],reversalOf?:string)=>{if(!/^\d{4}-\d{2}-\d{2}$/.test(date)||Number.isNaN(Date.parse(date)))throw new Error('Invalid accounting date.');if(date<=b.company.lockedThrough)throw new Error('This accounting period is locked.');assertBalanced(lines);b.journals.push({id:id(),date,description,source,lines,reversalOf});};
 if(a.type==='contact'){
  const c=a.contact as Contact;if(!c.name.trim())throw new Error('Contact name is required.');if(!['customer','supplier'].includes(c.kind))throw new Error('Invalid contact type.');const i=b.contacts.findIndex(x=>x.id===c.id);if(i>=0)b.contacts[i]=c;else b.contacts.push(c);
 }else if(a.type==='deleteContact'){
  if(b.invoices.some(i=>i.contactId===a.id))throw new Error('Contacts used by documents cannot be deleted.');b.contacts=b.contacts.filter(c=>c.id!==a.id);
 }else if(a.type==='invoice'){
  const i=a.invoice as Invoice;if(!b.contacts.some(c=>c.id===i.contactId&&c.kind==='customer'))throw new Error('Choose a customer.');if(i.due<i.date)throw new Error('Due date cannot precede issue date.');if(b.invoices.some(x=>x.id===i.id))throw new Error('Document already exists.');b.invoices.push({...i,...totals(i.items),number:`${i.kind==='quotation'?'QUO':'INV'}-${String(b.invoices.length+1).padStart(4,'0')}`,status:'draft',paid:'0.00'});
 }else if(a.type==='deleteDraft'){
  const i=b.invoices.find(i=>i.id===a.id);if(!i||i.status!=='draft')throw new Error('Only drafts can be deleted.');b.invoices=b.invoices.filter(i=>i.id!==a.id);
 }else if(a.type==='convert'){
  const q=b.invoices.find(i=>i.id===a.id&&i.kind==='quotation');if(!q)throw new Error('Quotation not found.');b.invoices.push({...q,id:id(),number:`INV-${String(b.invoices.length+1).padStart(4,'0')}`,kind:'invoice',status:'draft',paid:'0.00'});
 }else if(a.type==='issue'){
  const i=b.invoices.find(i=>i.id===a.id);if(!i||i.status!=='draft'||i.kind!=='invoice')throw new Error('Select a draft invoice.');
  const lines=[{account:'1100',debit:i.total,credit:'0.00'},{account:'4000',debit:'0.00',credit:i.net}];if(new Decimal(i.tax).gt(0))lines.push({account:'2100',debit:'0.00',credit:i.tax});
  if(i.date!==date)throw new Error('Posting date must match invoice date.');post(`Invoice ${i.number}`,i.id,lines);i.status='posted';
 }else if(a.type==='payment'){
  const i=b.invoices.find(i=>i.id===a.id&&i.status==='posted');if(!i)throw new Error('Select a posted invoice.');if(date<i.date)throw new Error('Payment cannot precede invoice.');const amount=positive(a.amount);if(!amount.eq(money(amount)))throw new Error('Use two decimal places.');if(amount.gt(new Decimal(i.total).sub(i.paid)))throw new Error('Payment exceeds outstanding balance.');post(`Payment · ${i.number}`,i.id,[{account:'1000',debit:money(amount),credit:'0.00'},{account:'1100',debit:'0.00',credit:money(amount)}]);i.paid=money(amount.add(i.paid));
 }else if(a.type==='expense'){
  const e=a.expense as Expense;const amount=positive(e.amount);if(!e.description.trim()||accounts[e.account]?.type!=='expense')throw new Error('Enter a description and valid expense account.');if(!amount.eq(money(amount)))throw new Error('Use two decimal places.');post(e.description,e.id,[{account:e.account,debit:money(amount),credit:'0.00'},{account:'1000',debit:'0.00',credit:money(amount)}]);b.expenses.push({...e,amount:money(amount)});
 }else if(a.type==='journal'){
  if(!String(a.description||'').trim())throw new Error('Enter a journal description.');const lines=a.lines as Line[];if(lines.some(l=>['1100','2000','2100','4000'].includes(l.account)))throw new Error('Use source documents for control and sales accounts.');post(String(a.description),a.key,lines);
 }else if(a.type==='reverse'){
  const j=b.journals.find(j=>j.id===a.id);if(!j||j.reversalOf||b.journals.some(x=>x.reversalOf===j.id))throw new Error('Journal is missing or already reversed.');
  if(b.invoices.some(i=>i.id===j.source))throw new Error('Invoice corrections require the credit-note workflow, which is not available in this release.');
  if(date<j.date)throw new Error('Reversal cannot precede original.');post(`Reversal · ${j.description}`,j.source,j.lines.map(l=>({...l,debit:l.credit,credit:l.debit})),j.id);
 }else if(a.type==='settings'){
  const c=a.company as Company;if(!c.name.trim()||!['ZAR','USD','BWP','EUR','GBP'].includes(c.currency))throw new Error('Enter a company name and supported currency.');if(b.journals.length&&c.currency!==b.company.currency)throw new Error('Currency cannot change after posting.');if(c.lockedThrough<b.company.lockedThrough)throw new Error('Reopening a period requires an authorised administrator workflow.');b.company={...b.company,...c};
 }else throw new Error('Unsupported operation.');
 b.keys.push(a.key);return b;
}
export function emptyBooks(name='Your company',currency='ZAR'):Books{return {company:{id:id(),name,currency,country:'South Africa',yearStart:`${new Date().getFullYear()}-01-01`,lockedThrough:'',modules:['Sales','Customers','Suppliers','Expenses','Banking','Accounting','Reports']},contacts:[],invoices:[],expenses:[],journals:[],keys:[]};}
export function seedBooks():Books{
 let b=emptyBooks('Acacia Trading Co.');const now=today();
 const contacts=[{id:id(),name:'Ubuntu Design Studio',email:'accounts@example.com',kind:'customer' as const,terms:30},{id:id(),name:'Karoo Collective',email:'hello@example.com',kind:'customer' as const,terms:14},{id:id(),name:'Highveld Supplies',email:'orders@example.com',kind:'supplier' as const,terms:30}];b.contacts=contacts;
 b=reduceBooks(b,{type:'journal',key:id(),date:now,description:'Opening capital',lines:[{account:'1000',debit:'80000.00',credit:'0.00'},{account:'3000',debit:'0.00',credit:'80000.00'}]});
 for(let n=0;n<5;n++){const date=new Date();date.setDate(date.getDate()-[24,18,12,6,0][n]);const d=date.toISOString().slice(0,10);const due=new Date(date);due.setDate(due.getDate()+14);const inv:Invoice={id:id(),number:'',contactId:contacts[n%2].id,date:d,due:due.toISOString().slice(0,10),kind:'invoice',status:'draft',items:[{description:['Brand strategy & consulting','Business advisory retainer','Website development','Quarterly consulting','Implementation services'][n],quantity:'1',price:['18500','12000','24500','9600','15800'][n],tax:'0'}],total:'0',net:'0',tax:'0',paid:'0'};
 b=reduceBooks(b,{type:'invoice',key:id(),invoice:inv});b=reduceBooks(b,{type:'issue',key:id(),id:inv.id,date:d});if(n<3)b=reduceBooks(b,{type:'payment',key:id(),id:inv.id,date:now,amount:inv.items[0].price});}
 for(const [description,amount,account] of [['Office rent','8500','6300'],['Team salaries','18600','6200'],['Software subscriptions','1450','6100']]){const e={id:id(),description,amount,account,date:now};b=reduceBooks(b,{type:'expense',key:id(),date:now,expense:e});}
 return b;
}

export type ExpenseRequest=Expense&{status:'pending'|'approved'|'rejected';createdBy?:string};
