import test from "node:test";
import assert from "node:assert/strict";
import { createQueryCache } from "../lib/client";

test("admin navigation coalesces pending reads and isolates each session",async t=>{
  const fetch=t.mock.method(globalThis,"fetch",async()=>Response.json({name:"sample"}));
  const cache=createQueryCache(),other=createQueryCache();
  const one=cache.load("employees"),two=cache.load("employees");
  assert.equal(one,two);
  await one;
  assert.equal(fetch.mock.callCount(),1);
  assert.deepEqual(cache.read("employees")?.value,{name:"sample"});
  assert.equal(other.read("employees"),undefined);
  assert.equal(cache.read("employees?page=2"),undefined);
  await cache.load("employees",true);
  assert.equal(fetch.mock.callCount(),2);
});

test("late responses never refill an invalidated admin cache",async t=>{
  const cache=createQueryCache();
  const responses:Array<(v:Response)=>void>=[];
  t.mock.method(globalThis,"fetch",()=>new Promise<Response>(resolve=>responses.push(resolve)));
  const previous=cache.load("dashboard");
  cache.clear();
  const current=cache.load("dashboard");
  responses[1](Response.json({active:2}));
  await current;
  responses[0](Response.json({active:1}));
  await previous;
  assert.deepEqual(cache.read("dashboard")?.value,{active:2});
});

test("admin results are bounded and expire after thirty seconds",async t=>{
  let now=1000;
  t.mock.method(Date,"now",()=>now);
  t.mock.method(globalThis,"fetch",async()=>Response.json([]));
  const cache=createQueryCache();
  for(let i=1;i<=33;i++)await cache.load("audit?page="+i);
  assert.equal(cache.read("audit?page=1"),undefined);
  assert.deepEqual(cache.read("audit?page=2")?.value,[]);
  now+=30000;
  assert.equal(cache.read("audit?page=33"),undefined);
});
