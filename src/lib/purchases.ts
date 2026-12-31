import Decimal from 'decimal.js';
import {Action,id,Item,money,totals} from './accounting';
import {GoodsReceipt,PurchaseOrder,SupplierBill} from './models';
import {CompleteBooks,dateValue,decimalValue,expenseAccount,postJournal,receivedQuantity,textValue,validateItems} from './operations-core';
export const purchaseActions=['purchaseOrder','approveOrder','receiveOrder','billDraft','postBill','supplierPayment','deletePurchaseDraft'];
export function handlePurchases(b:CompleteBooks,a:Action){
 if(!purchaseActions.includes(a.type))return false;
 const supplier=(supplierId:string)=>{if(!b.contacts.some(c=>c.id===supplierId&&c.kind==='supplier'))throw new Error('Choose an existing supplier.');};
 const number=(prefix:string)=>`${prefix}-${String(++b.purchaseSequence).padStart(4,'0')}`;
 if(a.type==='purchaseOrder'){
  const v=a.order as PurchaseOrder;supplier(v.supplierId);dateValue(v.date);dateValue(v.expected);if(v.expected<v.date)throw new Error('Expected receipt cannot precede the order.');validateItems(v.items);expenseAccount(v.account);
  if(b.purchaseOrders.some(o=>o.id===v.id))throw new Error('Order already exists.');
  b.purchaseOrders.push({...v,...totals(v.items),reference:textValue(v.reference,'Reference',120),number:number('PO'),status:'draft'});
 }else if(a.type==='approveOrder'){
  const o=b.purchaseOrders.find(o=>o.id===a.id);if(!o||o.status!=='draft')throw new Error('Choose a draft purchase order.');o.status='approved';
 }else if(a.type==='receiveOrder'){
  const r=a.receipt as GoodsReceipt;dateValue(r.date);const o=b.purchaseOrders.find(o=>o.id===r.orderId);if(!o||!['approved','partial'].includes(o.status))throw new Error('Choose an approved order with outstanding receipts.');if(r.date<o.date)throw new Error('Receipt cannot precede the order.');
  if(!Array.isArray(r.items)||!r.items.length||r.items.length>o.items.length)throw new Error('Enter quantities received.');
  const positions=new Set<number>();for(const l of r.items){if(!Number.isInteger(l.position)||!o.items[l.position]||positions.has(l.position))throw new Error('Invalid or duplicated receipt line.');positions.add(l.position);const qty=decimalValue(l.quantity,6);if(qty.lte(0)||qty.add(receivedQuantity(b,o.id,l.position)).gt(o.items[l.position].quantity))throw new Error('Receipt quantity exceeds the quantity still on order.');}
  if(b.receipts.some(x=>x.id===r.id))throw new Error('Receipt already recorded.');b.receipts.push({...r,reference:textValue(r.reference,'Delivery reference',120)});
  o.status=o.items.every((l,n)=>receivedQuantity(b,o.id,n).eq(l.quantity))?'received':'partial';
 }else if(a.type==='billDraft'){
  const v=a.bill as SupplierBill;let items:Item[]=v.items,account=v.account,supplierId=v.supplierId;
  if(v.orderId){const o=b.purchaseOrders.find(o=>o.id===v.orderId&&o.status==='received');if(!o)throw new Error('The purchase order must be fully received before billing.');if(b.bills.some(x=>x.orderId===v.orderId))throw new Error('This order already has a bill.');items=structuredClone(o.items);account=o.account;supplierId=o.supplierId;}
  supplier(supplierId);validateItems(items);expenseAccount(account);dateValue(v.date);dateValue(v.due);if(v.due<v.date)throw new Error('Due date cannot precede the bill date.');
  const reference=textValue(v.reference,'Supplier invoice reference',120,true);if(b.bills.some(x=>x.supplierId===supplierId&&x.reference.toLowerCase()===reference.toLowerCase()))throw new Error('This supplier invoice reference is already recorded.');if(b.bills.some(x=>x.id===v.id))throw new Error('Bill already exists.');
  b.bills.push({...v,items,account,supplierId,reference,...totals(items),number:number('BILL'),status:'draft',paid:'0.00',recoverTax:v.recoverTax===true});
 }else if(a.type==='postBill'){
  const v=b.bills.find(v=>v.id===a.id);if(!v||v.status!=='draft')throw new Error('Choose a draft supplier bill.');if(a.date!==v.date)throw new Error('Posting date must match the bill date.');
  if(v.orderId){const o=b.purchaseOrders.find(o=>o.id===v.orderId);if(!o||o.status!=='received'||o.supplierId!==v.supplierId||o.account!==v.account||!new Decimal(o.total).eq(v.total)||JSON.stringify(o.items)!==JSON.stringify(v.items)||!o.items.every((l,n)=>receivedQuantity(b,o.id,n).eq(l.quantity)))throw new Error('Three-way matching failed. Review the order, receipts and bill.');}
  const tax=new Decimal(v.tax);const lines=[{account:v.account,debit:v.recoverTax?v.net:v.total,credit:'0.00'},{account:'2000',debit:'0.00',credit:v.total}];if(v.recoverTax&&tax.gt(0))lines.push({account:'1200',debit:v.tax,credit:'0.00'});
  postJournal(b,v.date,`Supplier bill ${v.number}`,v.id,lines);v.status='posted';if(v.orderId)b.purchaseOrders.find(o=>o.id===v.orderId)!.status='billed';
 }else if(a.type==='supplierPayment'){
  const v=b.bills.find(v=>v.id===a.id&&v.status==='posted');if(!v)throw new Error('Choose a posted supplier bill.');const amount=decimalValue(a.amount);const date=dateValue(a.date);if(amount.lte(0)||amount.gt(new Decimal(v.total).sub(v.paid)))throw new Error('Payment must be positive and cannot exceed the supplier balance.');if(date<v.date)throw new Error('Payment cannot precede the supplier bill.');
  const j=postJournal(b,date,`Supplier payment ${v.number}`,v.id,[{account:'2000',debit:money(amount),credit:'0.00'},{account:'1000',debit:'0.00',credit:money(amount)}]);
  b.supplierPayments.push({id:a.key,billId:v.id,date,amount:money(amount),journalId:j.id});v.paid=money(amount.add(v.paid));
 }else{
  if(a.kind==='order'){const o=b.purchaseOrders.find(o=>o.id===a.id&&o.status==='draft');if(!o)throw new Error('Only draft orders can be deleted.');b.purchaseOrders=b.purchaseOrders.filter(o=>o.id!==a.id);}
  else {const bill=b.bills.find(x=>x.id===a.id&&x.status==='draft');if(!bill)throw new Error('Only draft supplier bills can be deleted.');b.bills=b.bills.filter(x=>x.id!==a.id);}
 }
 return true;
}
