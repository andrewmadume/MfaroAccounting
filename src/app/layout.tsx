import type { Metadata, Viewport } from 'next';
import './globals.css';
export const metadata: Metadata = {title:'MfaroAccounting · Big Ideas. Smarter Accounting.',description:'Your business, beautifully balanced. The financial workspace by Mfaro Software.',manifest:'/manifest.webmanifest',icons:{icon:'/icon.svg',apple:'/icon-192.png'}};
export const viewport: Viewport = {width:'device-width',initialScale:1,themeColor:'#001B64'};
export default function Layout({children}:{children:React.ReactNode}) {return <html lang="en"><body>{children}</body></html>}
