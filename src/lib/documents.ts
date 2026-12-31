import {createInvoicePDF} from './invoice-pdf';
import type {InvoiceTemplate} from './models';
import type {Books,Invoice} from './accounting';
export function download(blob:Blob,name:string){const u=URL.createObjectURL(blob);const a=document.createElement('a');a.href=u;a.download=name;a.click();setTimeout(()=>URL.revokeObjectURL(u),2000);}
export const csvCell=(v:unknown)=>'"'+String(v??'').replace(/^[=+@\-\t\r]/,"'$&").replace(/"/g,'""')+'"';
export function exportCSV(rows:unknown[][],name:string){download(new Blob(['\uFEFF'+rows.map(r=>r.map(csvCell).join(',')).join('\r\n')],{type:'text/csv;charset=utf-8'}),name);}
export function parseCSV(text:string):string[][]{
 if(text.length>2_000_000)throw new Error('CSV must be smaller than 2 MB.');
 const rows:string[][]=[];let row:string[]=[],field='',quoted=false;
 text=text.replace(/^\uFEFF/,'');
 for(let i=0;i<text.length;i++){const c=text[i];if(c==='"'){if(quoted&&text[i+1]==='"'){field+='"';i++;}else quoted=!quoted;}else if(c===','&&!quoted){row.push(field);field='';}else if((c==='\n'||c==='\r')&&!quoted){if(c==='\r'&&text[i+1]==='\n')i++;row.push(field);if(row.some(Boolean))rows.push(row);row=[];field='';}else field+=c;}
 if(quoted)throw new Error('CSV has an unclosed quoted field.');row.push(field);if(row.some(Boolean))rows.push(row);return rows;
}
export async function invoicePDF(b:Books,i:Invoice,demo:boolean,template?:InvoiceTemplate){download(new Blob([new Uint8Array(await createInvoicePDF(b,i,demo,template))],{type:'application/pdf'}),i.number+'.pdf');}
