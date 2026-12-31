import Decimal from 'decimal.js';
import {Action,balance,Books,money} from './accounting';
import {BankStatement,StatementLine} from './models';
import {cashLegs,CompleteBooks,dateValue,decimalValue,normalizeBooks,textValue} from './operations-core';
export const reconciliationActions=['importStatement','matchStatement','unmatchStatement','finalizeStatement','deleteStatement'];
export function reconciliationSummary(books:Books,statementId:string){
 const b=normalizeBooks(books);const s=b.statements.find(s=>s.id===statementId);if(!s)throw new Error('Statement not found.');
 const lines=b.statementLines.filter(l=>l.statementId===s.id);const baseline=b.statements.map(s=>s.from).sort()[0]||s.from;
 const relevant=new Set(b.statements.filter(x=>x.id===s.id||(x.status==='finalized'&&x.to<s.from)).map(x=>x.id));
 const matched=new Set(b.statementLines.filter(l=>l.journalId&&relevant.has(l.statementId)).map(l=>`${l.journalId}:${l.position}`));
 const outstanding=cashLegs(b).filter(l=>l.date>=baseline&&l.date<=s.to&&!matched.has(`${l.journalId}:${l.position}`));
 const adjustment=outstanding.reduce((n,l)=>n.add(l.amount),new Decimal(0));const adjusted=new Decimal(s.closing).add(adjustment);const book=balance(b,'1000','',s.to);
 return {statement:s,lines,outstanding,unmatched:lines.filter(l=>!l.journalId).length,adjustment:money(adjustment),adjusted:money(adjusted),book,difference:money(adjusted.sub(book))};
}
export function handleReconciliation(b:CompleteBooks,a:Action){
 if(!reconciliationActions.includes(a.type))return false;
 if(a.type==='importStatement'){
  const s=a.statement as BankStatement;const lines=a.lines as StatementLine[];dateValue(s.from);dateValue(s.to);if(s.to<s.from)throw new Error('Statement end must be on or after its start.');const opening=decimalValue(s.opening,2,true),closing=decimalValue(s.closing,2,true);
  if(b.statements.some(x=>x.id===s.id||!(x.to<s.from||x.from>s.to)))throw new Error('A statement already covers this date range.');
  const last=b.statements.filter(x=>x.status==='finalized').sort((x,y)=>x.to.localeCompare(y.to)).at(-1);if(last&&s.from<=last.to)throw new Error('Statement overlaps a finalized period.');
  if(!Array.isArray(lines)||!lines.length||lines.length>500)throw new Error('Import between 1 and 500 statement lines.');const externalIds=new Set<string>();const ids=new Set<string>();let sum=new Decimal(0);
  for(const l of lines){dateValue(l.date);if(l.date<s.from||l.date>s.to)throw new Error('Every statement transaction must fall within the date range.');const ext=textValue(l.externalId,'External ID',160,true);if(externalIds.has(ext)||b.statementLines.some(x=>x.externalId===ext)||ids.has(l.id)||b.statementLines.some(x=>x.id===l.id))throw new Error('Duplicate statement transaction ID. Nothing was imported.');externalIds.add(ext);ids.add(l.id);const amount=decimalValue(l.amount,2,true);if(amount.isZero())throw new Error('Statement transactions cannot be zero.');textValue(l.description,'Description',500,true);sum=sum.add(amount);}
  if(!opening.add(sum).eq(closing))throw new Error('Opening balance plus imported transactions does not equal the closing balance.');
  b.statements.push({...s,name:textValue(s.name,'Statement name',160,true),opening:money(opening),closing:money(closing),status:'open'});
  b.statementLines.push(...lines.map(l=>({id:l.id,statementId:s.id,externalId:l.externalId.trim(),date:l.date,description:l.description.trim(),amount:money(l.amount)})));
 }else if(a.type==='matchStatement'||a.type==='unmatchStatement'){
  const l=b.statementLines.find(l=>l.id===a.id);const s=b.statements.find(s=>s.id===l?.statementId);if(!l||!s||s.status!=='open')throw new Error('Only open statement lines can be changed.');
  if(a.type==='unmatchStatement'){delete l.journalId;delete l.position;}
  else {if(l.journalId)throw new Error('Unmatch this statement line before choosing another entry.');const leg=cashLegs(b).find(x=>x.journalId===a.journalId&&x.position===Number(a.position));if(!leg||leg.date>s.to||!new Decimal(leg.amount).eq(l.amount))throw new Error('Choose an equal signed cash-book amount dated on or before the statement end.');const baseline=b.statements.map(x=>x.from).sort()[0];if(leg.date<baseline)throw new Error('Entries before the opening baseline cannot be matched.');if(b.statementLines.some(x=>x.journalId===leg.journalId&&x.position===leg.position))throw new Error('That cash-book entry is already matched.');l.journalId=leg.journalId;l.position=leg.position;}
 }else{
  const s=b.statements.find(s=>s.id===a.id&&s.status==='open');if(!s)throw new Error('Choose an open statement.');
  if(a.type==='deleteStatement'){if(b.statementLines.some(l=>l.statementId===s.id&&l.journalId))throw new Error('Unmatch all lines before deleting an open import.');b.statementLines=b.statementLines.filter(l=>l.statementId!==s.id);b.statements=b.statements.filter(x=>x.id!==s.id);return true;}
  if(b.statements.some(x=>x.status==='open'&&x.from<s.from))throw new Error('Finalize the earliest open statement first.');
  const last=b.statements.filter(x=>x.status==='finalized').sort((x,y)=>x.to.localeCompare(y.to)).at(-1);
  if(last){const next=new Date(last.to);next.setUTCDate(next.getUTCDate()+1);if(next.toISOString().slice(0,10)!==s.from||!new Decimal(s.opening).eq(last.closing))throw new Error('Statement periods must be contiguous and the opening must match the previous closing balance.');}
  else if(!new Decimal(s.opening).eq(b.journals.filter(j=>j.date<s.from).flatMap(j=>j.lines).filter(l=>l.account==='1000').reduce((n,l)=>n.add(l.debit).sub(l.credit),new Decimal(0))))throw new Error('First statement opening must match the cash-book balance before the start date. Start earlier to include uncleared entries.');
  const result=reconciliationSummary(b,s.id);if(result.unmatched||!new Decimal(result.difference).isZero())throw new Error('Match every bank line and resolve the reconciliation difference before finalizing.');s.status='finalized';
 }
 return true;
}
