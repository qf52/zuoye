"use strict";
const labels = {total:"有效请求", unique:"独立 IP", skipped:"无效行", errors:"5xx 次数"};
function parseRow(line) {
  const match = /^([^,]+),("(?:[^"]|"")*"|[^,]*),(\d+)$/.exec(line);
  if (!match) throw new Error("CSV 行格式不正确");
  let key = match[2];
  if (key.startsWith('"')) key = key.slice(1, -1).replaceAll('""', '"');
  return {metric:match[1], key, value:Number(match[3])};
}
function elt(tag, content) {
  const el = document.createElement(tag);
  if (content !== undefined) el.textContent = content;
  return el;
}
function table(rows, id, label, bars) {
  const target = document.getElementById(id);
  if (rows.length === 0) { target.textContent = "暂无记录"; return; }
  const t = elt("table"), head = t.createTHead().insertRow();
  head.append(elt("th",label), elt("th","请求数"));
  const body = t.createTBody();
  const max = Math.max(1,...rows.map(r=>r.value));
  for (const r of rows) {
    const row = body.insertRow();
    row.insertCell().textContent = r.key;
    const value = row.insertCell();
    if (bars) {const p=elt("progress");p.max=max;p.value=r.value;p.setAttribute("aria-label",r.key);value.append(p);}
    value.append(r.value.toLocaleString("zh-CN"));
  }
  target.replaceChildren(t);
}
async function show() {
  const res = await fetch("/report/summary.csv", {cache:"no-store"});
  if (!res.ok) throw new Error("请先运行 analyze.sh 或 deploy.sh");
  const lines = (await res.text()).trim().split(/\r?\n/);
  if (lines.shift() !== "metric,key,value") throw new Error("CSV 表头不正确");
  const rows = lines.map(parseRow);
  for (const r of rows.filter(r=>Object.hasOwn(labels,r.metric))) {
    const c=elt("div");c.className="card";
    c.append(elt("span",labels[r.metric]),elt("strong",r.value.toLocaleString("zh-CN")));
    document.getElementById("totals").append(c);
  }
  table(rows.filter(r=>r.metric==="url"),"urls","页面",false);
  table(rows.filter(r=>r.metric==="status"),"statuses","状态码",false);
  table(rows.filter(r=>r.metric==="error"),"errors","状态码与页面",false);
  const hours=rows.filter(r=>r.metric==="hour");
  const peak=Math.max(0,...hours.map(r=>r.value));
  document.getElementById("peak").textContent=peak ? "峰值 "+hours.filter(r=>r.value===peak).map(r=>r.key+":00").join("、")+"，"+peak.toLocaleString("zh-CN")+" 次" : "暂无访问";
  table(hours,"hours","小时",true);
  document.getElementById("status").textContent="统计已加载";
}
show().catch(err=>{document.getElementById("status").textContent=err.message;});
