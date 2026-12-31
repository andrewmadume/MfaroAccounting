import Decimal from 'decimal.js';
import {accounts,assertBalanced,balance,Books,id,Item,Journal,Line,money,totals} from './accounting';
import {documentDefaults,DocumentSettings} from './models';
export function normalizeBooks(b:Books){return {...b,company:{...b.company,documents:{...documentDefaults,...b.company.documents}},expenseRequests:b.expenseRequests||[],customerCredits:b.customerCredits||[],purchaseSequence:b.purchaseSequence||0,purchaseOrders:b.purchaseOrders||[],receipts:b.receipts||[],bills:b.bills||[],supplierPayments:b.supplierPayments||[],statements:b.statements||[],statementLines:b.statementLines||[],commandPayloads:b.commandPayloads||{}};}
export type CompleteBooks=ReturnType<typeof normalizeBooks>;
export function dateValue(value:unknown,label='Date'){
 const s=String(value||'');if(!/^\d{4}-\d{2}-\d{2}$/.test(s)||Number.isNaN(Date.parse(s))||new Date(s).toISOString().slice(0,10)!==s)throw new Error(`${label} must be a valid date.`);return s;
}
export function decimalValue(value:unknown,places=2,allowNegative=false){
 const s=String(value??'');const pattern=new RegExp(`^${allowNegative?'-?':''}\\d{1,12}(?:\\.\\d{1,${places}})?$`);
 if(!pattern.test(s))throw new Error(`Enter a finite amount with up to ${places} decimal places.`);
 return new Decimal(s);
}
export function textValue(value:unknown,label:string,max=500,required=false){const s=String(value??'').trim();if(s.length>max||(required&&!s))throw new Error(`${label} ${required?'is required and ':''}must be at most ${max} characters.`);return s;}
export function validateItems(items:Item[]){if(!Array.isArray(items)||!items.length||items.length>200)throw new Error('Add between 1 and 200 line items.');for(const i of items){textValue(i.description,'Description',1000,true);if(decimalValue(i.quantity,6).lte(0)||decimalValue(i.price,6).lte(0))throw new Error('Quantity and unit price must be positive.');if(decimalValue(i.tax,4).gt(100))throw new Error('Tax must be between 0 and 100%.');}const t=totals(items);if(new Decimal(t.net).lte(0)||new Decimal(t.total).gt('999999999999'))throw new Error('Document amount exceeds supported limit or rounds to zero.');}
export function postJournal(b:CompleteBooks,date:string,description:string,source:string,lines:Line[]):Journal{
 dateValue(date);if(date<=b.company.lockedThrough)throw new Error('This accounting period is locked.');assertBalanced(lines);
 const through=b.statements.filter(s=>s.status==='finalized').map(s=>s.to).sort().at(-1);
 if(through&&date<=through&&lines.some(l=>l.account==='1000'))throw new Error('Cash postings on or before the finalized reconciliation date are locked.');
 const j={id:id(),date,description,source,lines};b.journals.push(j);return j;
}
export function expenseAccount(code:string){if(!accounts[code]||!['expense','asset'].includes(accounts[code].type)||['1000','1100','1200'].includes(code))throw new Error('Choose a supported expense or equipment account.');return code;}
export function validateDocuments(input:DocumentSettings):DocumentSettings{
 const template=input.template;if(!['spacious','business'].includes(template))throw new Error('Choose a supported invoice template.');
 const result={...documentDefaults,template} as DocumentSettings;
 for(const key of ['address','phone','email','website','taxNumber','paymentDetails','terms'] as const)result[key]=textValue(input[key],key,key==='terms'||key==='paymentDetails'?2000:key==='address'?600:200);
 const logo=String(input.logo||'');if(logo.length>360000||(logo&&!/^data:image\/(png|jpeg);base64,[A-Za-z0-9+/=]+$/.test(logo)))throw new Error('Use a PNG or JPEG logo smaller than 256 KB.');result.logo=logo;return result;
}
export function supplierOutstanding(b:Books,supplierId:string){return money((b.bills||[]).filter(x=>x.supplierId===supplierId&&x.status==='posted').reduce((n,x)=>n.add(x.total).sub(x.paid),new Decimal(0)));}
export function canonical(value:unknown):string{if(Array.isArray(value))return '['+value.map(canonical).join(',')+']';if(value&&typeof value==='object')return '{'+Object.keys(value).sort().map(k=>JSON.stringify(k)+':'+canonical((value as Record<string,unknown>)[k])).join(',')+'}';return JSON.stringify(value);}
export function cashLegs(b:Books){return b.journals.flatMap(j=>j.lines.map((l,position)=>({journalId:j.id,position,date:j.date,description:j.description,amount:money(new Decimal(l.debit).sub(l.credit)),account:l.account}))).filter(l=>l.account==='1000');}
export function receivedQuantity(b:CompleteBooks,orderId:string,position:number){return b.receipts.filter(r=>r.orderId===orderId).flatMap(r=>r.items).filter(x=>x.position===position).reduce((n,x)=>n.add(x.quantity),new Decimal(0));}
export {balance};


export function invoiceOutstanding(i:import('./accounting').Invoice){return money(Decimal.max(new Decimal(i.total).sub(i.paid).sub(i.credited||0),0));}
