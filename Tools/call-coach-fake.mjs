#!/usr/bin/env node
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
//
// A stand-in for the call-coach engine, for testing the island's Meeting page
// without a model. It serves the engine's own endpoints on 127.0.0.1
// (GET /cards snapshot, GET /cards/stream server-sent events) and plays an
// invented call: every name, company and number below is made up.
//
// Usage: node Tools/call-coach-fake.mjs [--port 4747] [--speed 20] [--loop]
//   --speed 20 plays the call 20 times faster than its call times.
//   --loop starts the call again a few seconds after it ends.
import { createServer } from "node:http";
import { parseArgs } from "node:util";

const { values } = parseArgs({
  options: {
    port: { type: "string", default: "4747" },
    speed: { type: "string", default: "20" },
    loop: { type: "boolean", default: false },
  },
});
const speed = Number(values.speed) || 1;

// [call second, event]. Cards follow the engine's card module exactly.
const SCRIPT = [
  [0, { type: "status", data: { state: "listening", message: "Following the call" } }],
  [20, { type: "now", data: { at: "0:20", text: "Intro, Dana from Northwind Bakery joins" } }],
  [42, { type: "now", data: { at: "0:42", text: "Dana asks when the stock export covers the second warehouse" } }],
  [48, { type: "card", data: { kind: "answer", say: "The export works for the first warehouse today. For the second one, let me check what it needs, and we'll confirm it in writing after the call.", note: "She wants a date. Do not promise Friday.", source: "SOW v2, section 3", replaces: null } }],
  [95, { type: "now", data: { at: "1:35", text: "Dana explains the returns rule" } }],
  [101, { type: "card", data: { kind: "ask", say: "Just to be sure I have it right: returns after ninety days never count, even for damaged items?", note: "New rule. The pack says all returns count.", source: "call, 1:35", replaces: null } }],
  [150, { type: "now", data: { at: "2:30", text: "Dana asks for a price on the second warehouse" } }],
  [156, { type: "card", data: { kind: "warn", say: "Let's scope it first, and we'll send the price in writing.", note: "No prices on the call.", source: "Steven's rules", replaces: null } }],
  [210, { type: "card", data: { kind: "correction", say: "Correction: the export covers both bakeries' first warehouse, not only the main one.", note: "The earlier answer missed the Eastside site.", source: "SOW v2, section 3.1", replaces: "c_1" } }],
  [250, { type: "now", data: { at: "4:10", text: "Wrap-up, who does what" } }],
  [256, { type: "card", data: { kind: "next-step", say: "We send the scope for the second warehouse by Wednesday; Dana sends the returns policy.", note: "Repeat it back before the call ends.", source: null, replaces: null } }],
  [270, { type: "card", data: { kind: "answer", say: "Thanks, Dana. You'll have the written scope on Wednesday, and we'll pick up the returns rule from your policy.", note: "Close on the two next steps.", source: null, replaces: null } }],
];

// The brief the engine builds from its context pack, also invented.
const BRIEF = {
  title: "Northwind Bakery: stock export, phase 2",
  people: ["Dana Reyes (Northwind)", "Marco Lin (Northwind)", "Steven"],
  goal: "Agree the scope for the second warehouse and confirm the returns rule.",
  open: ["Second warehouse export: date and scope", "Returns policy after ninety days", "Eastside bakery site: in or out", "Price: send in writing only"],
};

let cards = [];
let now = null;
let status = { state: "waiting", message: "Waiting for the transcript" };
const listeners = new Set();

function emit(event) {
  if (event.type === "card") {
    const card = { id: `c_${cards.length + 1}`, at: clock(event.second), ...event.data };
    cards.push(card);
    event = { type: "card", data: card };
  } else if (event.type === "now") now = event.data;
  else status = event.data;
  for (const listener of listeners) listener(event);
  if (event.type === "card") console.log(`${event.data.at}  ${event.data.id}  ${event.data.kind}  ${event.data.say}`);
}

function clock(second) {
  return `${Math.floor(second / 60)}:${String(second % 60).padStart(2, "0")}`;
}

async function play() {
  for (;;) {
    cards = [];
    now = null;
    status = { state: "waiting", message: "Waiting for the transcript" };
    let at = 0;
    for (const [second, event] of SCRIPT) {
      await new Promise((resolve) => setTimeout(resolve, ((second - at) * 1000) / speed));
      at = second;
      emit({ ...event, second });
    }
    emit({ type: "status", data: { state: "ended", message: "Replay finished" } });
    if (!values.loop) return;
    await new Promise((resolve) => setTimeout(resolve, 6000));
  }
}

createServer((req, res) => {
  const host = (req.headers.host ?? "").replace(/:\d+$/, "");
  if (!["127.0.0.1", "localhost"].includes(host)) return void res.writeHead(403).end();
  const path = (req.url ?? "/").split("?")[0];
  if (path === "/cards") {
    res.writeHead(200, { "content-type": "application/json", "cache-control": "no-store" });
    return void res.end(JSON.stringify({ now, status, cards, brief: BRIEF }));
  }
  if (path !== "/cards/stream") return void res.writeHead(404).end();
  res.writeHead(200, { "content-type": "text/event-stream", "cache-control": "no-store" });
  const send = ({ type, data }) => {
    const id = type === "card" ? `id: ${data.id}\n` : "";
    res.write(`${id}event: ${type}\ndata: ${JSON.stringify(data)}\n\n`);
  };
  const seen = cards.findIndex((card) => card.id === req.headers["last-event-id"]);
  send({ type: "status", data: status });
  send({ type: "brief", data: BRIEF });
  for (const card of cards.slice(seen + 1)) send({ type: "card", data: card });
  if (now) send({ type: "now", data: now });
  listeners.add(send);
  const ping = setInterval(() => res.write(": ping\n\n"), 15_000);
  res.on("close", () => {
    clearInterval(ping);
    listeners.delete(send);
  });
}).listen(Number(values.port), "127.0.0.1", () => {
  console.error(`Fake call coach on http://127.0.0.1:${values.port} (speed ${speed}x)`);
  play();
});
