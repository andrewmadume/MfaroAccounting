import {handleCustomerCredit} from './credits';
import {Action,accounts,Books,Invoice,reduceBooks} from './accounting';
import {InvoiceDetails} from './models';
import {postJournal,dateValue,decimalValue,canonical,normalizeBooks,textValue,validateDocuments,validateItems} from './operations-core';
import {handlePurchases} from './purchases';
import {handleReconciliation} from './reconciliation';
export function invoiceDetails(b:Books,invoice:Invoice):InvoiceDetails{
 const c=b.contacts.find(c=>c.id===invoice.contactId),v=invoice.details||{};
 const result:InvoiceDetails={template:v.template||b.company.documents?.template||'spacious',customerName:c?.name||'',customerTaxNumber:c?.taxNumber||'',billingAddress:v.billingAddress||c?.address||'',shippingAddress:v.shippingAddress||c?.deliveryAddress||'',issuer:{...validateDocuments(normalizeBooks(b).company.documents),name:b.company.name}};
 if(!['spacious','business'].includes(result.template!))throw new Error('Invalid invoice template.');
 for(const k of ['billingAddress','shippingAddress','customerReference','poNumber','salesperson','shipDate','shipVia','fob','terms','notes'] as const)result[k]=textValue(v[k]||result[k]||(k==='terms'?result.issuer?.terms:'')||'',k,k==='terms'||k==='notes'?2000:k.endsWith('Address')?600:160);
 return result;
}
export function applyAction(input:Books,action:Action):Books{
 let b=normalizeBooks(structuredClone(input));const payload=canonical(action);
 if(b.keys.includes(action.key)){if(b.commandPayloads[action.key]===payload)return input;throw new Error('This request key has already been used for different data.');}
 if(action.type==='expenseRequest'){const v=action.expense as import('./accounting').Expense;dateValue(v.date);const amount=decimalValue(v.amount);if(amount.lte(0)||!accounts[v.account]||accounts[v.account].type!=='expense')throw new Error('Invalid expense request.');b.expenseRequests.push({...v,description:textValue(v.description,'Description',1000,true),amount:amount.toFixed(2),status:'pending'});}
 else if(action.type==='approveExpense'||action.type==='rejectExpense'){const v=b.expenseRequests.find(e=>e.id===action.id&&e.status==='pending');if(!v)throw new Error('Pending expense request not found.');if(action.type==='approveExpense'){postJournal(b,v.date,v.description,v.id,[{account:v.account,debit:v.amount,credit:'0.00'},{account:'1000',debit:'0.00',credit:v.amount}]);b.expenses.push({id:v.id,date:v.date,description:v.description,amount:v.amount,account:v.account});v.status='approved';}else v.status='rejected';}
 else if(action.type==='documentSettings'){b.company.documents=validateDocuments(action.settings as never);}
 else if(handleCustomerCredit(b,action)||handlePurchases(b,action)||handleReconciliation(b,action)){}
 else {
  let a=structuredClone(action);if(a.type==='expense')throw new Error('Submit an expense request for approval.');
  if(a.type==='contact'){const c=a.contact as typeof b.contacts[number];for(const k of ['address','deliveryAddress','taxNumber'] as const)c[k]=textValue(c[k],k,k==='taxNumber'?160:600);const old=b.contacts.find(x=>x.id===c.id);if(old&&old.kind!==c.kind&&(b.invoices.some(x=>x.contactId===c.id)||b.bills.some(x=>x.supplierId===c.id)||b.purchaseOrders.some(x=>x.supplierId===c.id)))throw new Error('Contact type cannot change after it is used by a document.');}
  if(a.type==='deleteContact'&&(b.bills.some(x=>x.supplierId===a.id)||b.purchaseOrders.some(x=>x.supplierId===a.id)))throw new Error('This supplier is used by purchase documents.');
  if(a.type==='invoice'){const i=a.invoice as Invoice;validateItems(i.items);i.details=invoiceDetails(b,i);}
  if(a.type==='convert'){const source=b.invoices.find(x=>x.id===a.id);if(source){const next=normalizeBooks(reduceBooks(b,a));const invoice=next.invoices.at(-1)!;invoice.details=invoiceDetails(b,{...invoice,details:source.details});next.commandPayloads[action.key]=payload;return next;}}
  if(a.type==='reverse'){const j=b.journals.find(j=>j.id===a.id);if(j&&b.bills.some(x=>x.id===j.source))throw new Error('Supplier bills and payments require a source-document correction workflow.');}
  if(a.type==='payment'&&decimalValue(b.invoices.find(i=>i.id===a.id)?.credited||'0').gt(0))throw new Error('This invoice has been credited.');
  if(a.type==='journal'&&(a.lines as {account:string}[]).some(l=>['1200','2200'].includes(l.account)))throw new Error('Use supplier bills for the input-tax control account.');
  const count=b.journals.length;const next=normalizeBooks(reduceBooks(b,a));
  const through=b.statements.filter(s=>s.status==='finalized').map(s=>s.to).sort().at(-1);
  if(through&&next.journals.slice(count).some(j=>j.date<=through&&j.lines.some(l=>l.account==='1000')))throw new Error('Cash postings on or before the finalized reconciliation date are locked.');b=next;
 }
 if(!b.keys.includes(action.key))b.keys.push(action.key);b.commandPayloads[action.key]=payload;return b;
}
export function upgradeDemo(b:Books):Books{const result=normalizeBooks(b);if(!b.schemaVersion){result.company.modules=Array.from(new Set([...result.company.modules,'Purchases']));result.schemaVersion=2;}if(!b.securityVersion)result.company.modules=Array.from(new Set([...result.company.modules,'Documents']));result.securityVersion=1;return result;}
