"use client";
import {useRef,useState} from "react";
type Snapshot=Record<string,string>;
export function useFormHistory(names:string[],onRestore:(form:HTMLFormElement)=>void){
 const ref=useRef<HTMLFormElement>(null);
 const stack=useRef<Snapshot[]>([]),index=useRef(-1);
 const [position,setPosition]=useState({undo:false,redo:false});
 function snapshot(form:HTMLFormElement){const out:Snapshot={};for(const name of names){const field=form.elements.namedItem(name);if(field instanceof HTMLInputElement&&["text","number","date","search","email","url"].includes(field.type)||field instanceof HTMLTextAreaElement||field instanceof HTMLSelectElement)out[name]=field.value;}return out;}
 function update(){setPosition({undo:index.current>0,redo:index.current>=0&&index.current<stack.current.length-1});}
 function record(form:HTMLFormElement){const next=snapshot(form);if(JSON.stringify(next)===JSON.stringify(stack.current[index.current]))return;stack.current=[...stack.current.slice(0,index.current+1),next].slice(-50);index.current=stack.current.length-1;update();}
 function begin(form:HTMLFormElement){if(index.current<0)record(form);}
 function step(delta:number){const form=ref.current;const target=index.current+delta;if(!form||target<0||target>=stack.current.length)return;for(const [name,value] of Object.entries(stack.current[target])){const field=form.elements.namedItem(name);if(field instanceof HTMLInputElement&&["text","number","date","search","email","url"].includes(field.type)||field instanceof HTMLTextAreaElement||field instanceof HTMLSelectElement)field.value=value;}index.current=target;onRestore(form);update();}
 function clear(){stack.current=[];index.current=-1;update();}
 return {ref,begin,record,step,clear,...position};
}
