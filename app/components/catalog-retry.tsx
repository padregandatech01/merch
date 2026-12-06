"use client";
import {useRouter} from "next/navigation";
import {useTransition} from "react";
export default function CatalogRetry(){const router=useRouter();const [pending,start]=useTransition();return <button type="button" disabled={pending} onClick={()=>start(()=>router.refresh())}>{pending?"Retrying…":"Retry shop"}</button>;}
