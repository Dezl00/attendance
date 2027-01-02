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

test("results are bounded and expire after the stale window",async t=>{
  let now=1000;
  t.mock.method(Date,"now",()=>now);
  t.mock.method(globalThis,"fetch",async()=>Response.json([]));
  const cache=createQueryCache();
  for(let i=1;i<=49;i++)await cache.load("audit?page="+i);
  assert.equal(cache.read("audit?page=1"),undefined);
  assert.deepEqual(cache.read("audit?page=2")?.value,[]);
  now+=120000;
  assert.equal(cache.read("audit?page=49"),undefined);
});

test("returning to a page uses fresh data, refreshes stale data once and honours manual refresh",async t=>{
  let now=0,count=0;
  t.mock.method(Date,"now",()=>now);
  t.mock.method(globalThis,"fetch",async()=>Response.json({revision:++count}));
  const cache=createQueryCache();
  await cache.load("projects");
  await cache.load("attendance/today");
  now+=4500;
  await cache.load("attendance/today");
  assert.equal(count,2);
  now+=600;
  const background=cache.load("attendance/today");
  assert.equal(background,cache.load("attendance/today"));
  assert.deepEqual(cache.read("attendance/today")?.value,{revision:2});
  assert.deepEqual(await background,{revision:3});
  await cache.load("projects");
  assert.equal(count,3);
  await cache.load("projects",true);
  assert.equal(count,4);
  now+=30000;
  assert.equal(cache.read("attendance/today"),undefined);
  assert.ok(cache.read("projects"));
});

test("narrow writes keep unrelated results, attendance changes invalidate all dependent screens",async t=>{
  t.mock.method(globalThis,"fetch",async()=>Response.json([]));
  const cache=createQueryCache();
  for(const path of ["reports?locale=ar","notifications","notifications?inbox=1","saved-reports"])await cache.load(path);
  cache.invalidate("preferences");
  cache.invalidate("notifications/read-all");
  assert.equal(cache.read("notifications"),undefined);
  assert.equal(cache.read("notifications?inbox=1"),undefined);
  assert.ok(cache.read("saved-reports"));
  cache.invalidate("saved-reports");
  assert.equal(cache.read("saved-reports"),undefined);
  assert.ok(cache.read("reports?locale=ar"));
  // A save keeps lists on screen but refetches them; forms and today's state are dropped.
  for(const path of ["employees","employees/1","attendance/today","policy"])await cache.load(path);
  cache.invalidate("attendance/events");
  for(const path of ["reports?locale=ar","employees"])assert.ok(cache.read(path));
  for(const path of ["employees/1","attendance/today","policy"])assert.equal(cache.read(path),undefined);
  const calls=(globalThis.fetch as unknown as {mock:{callCount():number}}).mock.callCount();
  await cache.load("employees");
  assert.equal((globalThis.fetch as unknown as {mock:{callCount():number}}).mock.callCount(),calls+1);
});

test("failed reads are retryable and never cached as data",async t=>{
  let calls=0;
  t.mock.method(globalThis,"fetch",async()=>++calls===1?Response.json({error:"unavailable"},{status:503}):Response.json({ok:true}));
  const cache=createQueryCache();
  await assert.rejects(cache.load("attendance/history"),/unavailable/);
  assert.equal(cache.read("attendance/history"),undefined);
  assert.deepEqual(await cache.load("attendance/history"),{ok:true});
});
