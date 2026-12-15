"use client";
import { Children, Fragment, isValidElement, useId, useLayoutEffect, useRef, useState, type ReactNode } from "react";
import { Check, ChevronDown, Search } from "lucide-react";
import { useWorkspace } from "./workspace";

type Option = {value:string; label:string};
type Props = {
  children:ReactNode; value?:string; defaultValue?:string; name?:string;
  required?:boolean; disabled?:boolean; onChange?:(event:{target:{value:string}})=>void;
  onSearch?:(term:string)=>void; loading?:boolean;
};
function textOf(node:ReactNode):string {
  return Children.toArray(node).map(item=>isValidElement<{children:ReactNode}>(item)?textOf(item.props.children):String(item)).join("");
}
function optionsOf(children:ReactNode):Option[] {
  const result:Option[]=[];
  Children.forEach(children,item=>{
    if(!isValidElement<{value?:string;children:ReactNode}>(item))return;
    if(item.type===Fragment){result.push(...optionsOf(item.props.children));return;}
    const label=textOf(item.props.children);
    result.push({value:String(item.props.value??label),label});
  });
  return result;
}
const normalize=(text:string)=>text.toLowerCase().replace(/[أإآ]/g,"ا").replace(/[ً-ْـ]/g,"").trim();

export function SearchSelect({children,value,defaultValue,name,required,disabled,onChange,onSearch,loading}:Props){
  const {locale}=useWorkspace(), ar=locale==="ar",id=useId();
  const [local,setLocal]=useState(defaultValue??""),[open,setOpen]=useState(false);
  const [term,setTerm]=useState(""),[hover,setHover]=useState(0);
  const trigger=useRef<HTMLButtonElement>(null),popup=useRef<HTMLSpanElement>(null),search=useRef<HTMLInputElement>(null);
  const options=optionsOf(children),current=value??local,selected=options.find(o=>o.value===current);
  const filtered=options.filter(o=>normalize(o.label).includes(normalize(term)) || (onSearch&&term&&o.value&&o.value!==current));
  const index=Math.min(hover,filtered.length-1);
  function begin(){
    if(disabled)return;
    setTerm("");onSearch?.("");setHover(Math.max(0,options.findIndex(o=>o.value===current)));setOpen(true);
  }
  function close(){setOpen(false);trigger.current?.focus({preventScroll:true});}
  function choose(option:Option){
    close();setLocal(option.value);onChange?.({target:{value:option.value}});
  }
  useLayoutEffect(()=>{
    if(!open)return;
    const box=popup.current!,button=trigger.current!;
    // Top layer keeps the list inside its form and clear of scroll containers.
    box.showPopover?.();
    function place(){
      const r=button.getBoundingClientRect(),view=window.visualViewport;
      const h=view?.height??innerHeight,w=view?.width??innerWidth,top=view?.offsetTop??0;
      const width=Math.min(w-24,Math.max(236,r.width)),below=h+top-r.bottom-12,above=r.top-top-12;
      const flip=below<240&&above>below;
      box.style.width=width+"px";
      box.style.left=Math.max(12,Math.min(w-width-12,ar?r.right-width:r.left))+"px";
      box.style.maxHeight=Math.min(326,Math.max(120,flip?above:below))+"px";
      box.style.top=Math.max(top+4,Math.min(top+h-box.offsetHeight-4,flip?r.top-box.offsetHeight-5:r.bottom+5))+"px";
    }
    place();search.current?.focus({preventScroll:true});
    const observer=new ResizeObserver(place);observer.observe(box);observer.observe(button);
    function outside(e:Event){if(!button.parentElement?.contains(e.target as Node))setOpen(false);}
    function scroll(e:Event){if(!box.contains(e.target as Node))place();}
    document.addEventListener("pointerdown",outside);document.addEventListener("focusin",outside);
    document.addEventListener("scroll",scroll,true);window.addEventListener("resize",place);window.visualViewport?.addEventListener("resize",place);
    return ()=>{observer.disconnect();document.removeEventListener("pointerdown",outside);document.removeEventListener("focusin",outside);
      document.removeEventListener("scroll",scroll,true);window.removeEventListener("resize",place);window.visualViewport?.removeEventListener("resize",place);};
  },[open,ar]);
  useLayoutEffect(()=>{if(open)document.getElementById(id+"-"+index)?.scrollIntoView({block:"nearest"});},[open,id,index,term,loading]);
  return <span className="picker">
    <button type="button" className="picker-trigger" ref={trigger} disabled={disabled} aria-haspopup="listbox" aria-expanded={open} aria-controls={open?id:undefined}
      onClick={()=>open?close():begin()} onKeyDown={e=>{if(e.key==="ArrowDown"||e.key==="ArrowUp"){e.preventDefault();begin();}}}>
      <span>{selected?.label||current||"—"}</span><ChevronDown size={16}/></button>
    {(name||required)&&<input className="picker-value" tabIndex={-1} aria-hidden="true" name={name} required={required} disabled={disabled} value={current} onChange={()=>{}} onInvalid={e=>{e.preventDefault();begin();}}/>}
    {open&&<span className="picker-popup" popover="manual" ref={popup} onClick={e=>{if(e.target!==search.current)e.preventDefault();e.stopPropagation();}}>
      <span className="picker-search"><Search size={16}/><input type="search" ref={search} role="combobox" aria-controls={id} aria-expanded="true" aria-autocomplete="list"
        aria-label={ar?"بحث في الخيارات":"Search options"} placeholder={ar?"بحث في الخيارات…":"Search options…"}
        aria-activedescendant={index<0?undefined:id+"-"+index} value={term}
        onChange={e=>{e.stopPropagation();setTerm(e.target.value);setHover(0);onSearch?.(e.target.value);}}
        onKeyDown={e=>{
          if(e.key==="Tab"){close();return;}
          if(!["ArrowDown","ArrowUp","Enter","Escape"].includes(e.key)||e.nativeEvent.isComposing)return;
          e.preventDefault();e.stopPropagation();
          if(e.key==="Escape")close();
          else if(e.key==="Enter"){if(filtered[index]&&!loading)choose(filtered[index]);}
          else if(filtered.length)setHover((index+(e.key==="ArrowDown"?1:-1)+filtered.length)%filtered.length);
        }}/></span>
      <span className="picker-list" role="listbox" id={id} aria-busy={loading}>
        {loading||!filtered.length?<span role="status">{loading?(ar?"جارٍ البحث…":"Searching…"):(ar?"لا توجد نتائج":"No results")}</span>:
          filtered.map((o,i)=><span role="option" tabIndex={-1} onMouseDown={e=>e.preventDefault()} id={id+"-"+i} key={o.value} aria-selected={o.value===current} data-active={i===index}
            onPointerMove={e=>{if(e.pointerType==="mouse")setHover(i)}} onClick={()=>choose(o)}>{o.label}{o.value===current&&<Check size={16}/>}</span>)}
      </span>
    </span>}
  </span>;
}
