import type {Item} from './accounting';
export type InvoiceTemplate='spacious'|'business';
export type DocumentSettings={template:InvoiceTemplate;address:string;phone:string;email:string;website:string;taxNumber:string;paymentDetails:string;terms:string;logo:string};
export type InvoiceDetails={template?:InvoiceTemplate;customerName?:string;billingAddress?:string;shippingAddress?:string;customerTaxNumber?:string;customerReference?:string;poNumber?:string;salesperson?:string;shipDate?:string;shipVia?:string;fob?:string;terms?:string;notes?:string;issuer?:DocumentSettings&{name:string}};
export type PurchaseOrder={id:string;number:string;supplierId:string;date:string;expected:string;reference:string;account:string;items:Item[];net:string;tax:string;total:string;status:'draft'|'approved'|'partial'|'received'|'billed';createdBy?:string};
export type GoodsReceipt={id:string;orderId:string;date:string;reference:string;items:{position:number;quantity:string}[]};
export type SupplierBill={id:string;number:string;supplierId:string;orderId?:string;date:string;due:string;reference:string;account:string;recoverTax:boolean;items:Item[];net:string;tax:string;total:string;paid:string;status:'draft'|'posted';createdBy?:string};
export type SupplierPayment={id:string;billId:string;date:string;amount:string;journalId:string};
export type BankStatement={id:string;name:string;from:string;to:string;opening:string;closing:string;status:'open'|'finalized'};
export type StatementLine={id:string;statementId:string;externalId:string;date:string;description:string;amount:string;journalId?:string;position?:number};
export const documentDefaults:DocumentSettings={template:'spacious',address:'',phone:'',email:'',website:'',taxNumber:'',paymentDetails:'',terms:'Please quote the invoice number with your payment.',logo:''};

export type CustomerCredit={id:string;number:string;invoiceId:string;date:string;reason:string;net:string;tax:string;total:string;refundable:string;refunded:string};
