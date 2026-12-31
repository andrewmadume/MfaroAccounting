import {normalizeBooks} from './operations-core';
import {upgradeDemo} from './engine';
import {createClient} from '@supabase/supabase-js';
import type {Books} from './accounting';
const url=process.env.NEXT_PUBLIC_SUPABASE_URL;
const key=process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY;
export const supabase=url&&key?createClient(url,key,{auth:{flowType:'pkce',persistSession:true,autoRefreshToken:true,detectSessionInUrl:true}}):null;
const DB='mfaro-demo-v1';
async function db(){return new Promise<IDBDatabase>((resolve,reject)=>{const r=indexedDB.open(DB,1);r.onupgradeneeded=()=>r.result.createObjectStore('books');r.onsuccess=()=>resolve(r.result);r.onerror=()=>reject(r.error);});}
export async function readDemo():Promise<Books|null>{const d=await db();return new Promise((resolve,reject)=>{const tx=d.transaction('books');const r=tx.objectStore('books').get('demo');r.onsuccess=()=>resolve(r.result?upgradeDemo(r.result):null);r.onerror=()=>reject(r.error);tx.oncomplete=()=>d.close();});}
export async function saveDemo(books:Books){const d=await db();return new Promise<void>((resolve,reject)=>{const tx=d.transaction('books','readwrite');tx.objectStore('books').put(books,'demo');tx.oncomplete=()=>{d.close();resolve()};tx.onerror=()=>reject(tx.error);});}
export async function liveBooks(cid:string):Promise<Books>{if(!supabase)throw new Error('Supabase is not configured.');const {data,error}=await supabase.rpc('books_snapshot',{cid});if(error)throw error;return normalizeBooks(data as Books);}
