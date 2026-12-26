/* 사진대지 만들기 / Copyright (C) 2026 HS LABS / SPDX-License-Identifier: GPL-3.0-only */
/* 계약서 글자에서 공사명·위치·시공사 등을 찾아 준다. 찾지 못한 항목은 비워 두고 지어내지 않는다. */
const ContractReader = (() => {
  const LABELS = {
    contract: ["공사명", "계약명", "공사건명", "용역명", "사업명", "건명"],
    location: ["공사장소", "공사위치", "현장위치", "공사현장", "현장주소", "이행장소", "납품장소", "위치"],
    owner: ["발주자", "발주처", "발주기관", "도급인", "수요기관", "계약담당자"],
    builder: ["수급인", "시공사", "시공자", "계약상대자"],
    name: ["상호명", "상호", "회사명", "업체명", "법인명"],
    ceo: ["대표이사", "대표자", "성명"],
    addr: ["사업장소재지", "소재지", "주소"],
    stop: ["계약번호", "계약금액", "공사금액", "공급가액", "부가가치세", "계약보증금", "착공년월일", "착공일", "준공년월일", "준공예정년월일", "준공일", "공사기간", "계약기간", "계약일자", "계약년월일", "사업자등록번호", "사업자번호", "법인등록번호", "주민등록번호", "전화번호", "전화", "연락처", "지체상금율", "하자담보책임기간"],
  };
  const all = Object.entries(LABELS).flatMap(([type, ws]) => ws.map((w, rank) => ({ type, rank, w }))).sort((a, b) => b.w.length - a.w.length);
  const spaced = w => [...w].join("[ \\t]*");
  const RE = new RegExp(`(^[\\s\\d.,)(○◦●□■◇◆※*·ㆍ|-]*|\\t| {2,}|[ ](?=대표이사|대표자)|[ ](?=(?:${all.map(l => spaced(l.w)).join("|")})[ \\t]*(?:\\([^)\\n]{1,6}\\))?[ \\t]*[:：]))(${all.map(l => spaced(l.w)).join("|")})([ \\t]*\\([^)\\n]{1,6}\\))?(?=[ \\t]*[:：|]|[ \\t]|$)`, "g");
  const clean = s => s.replace(/^[\s:：|.\-]+/, "").replace(/[\s|]+$/, "").replace(/[ \t]+/g, " ");
  const unsign = s => clean(s.replace(/\d{6}-\*{7}/g, "").replace(/[(（]\s*(?:인|직인|서명|서명 또는 인|날인)\s*[)）]/g, "").replace(/\s+인$/, ""));
  function hits(line) {
    const out = []; let m; RE.lastIndex = 0;
    while ((m = RE.exec(line))) {
      const w = m[2].replace(/\s/g, ""), l = all.find(x => x.w === w);
      out.push({ ...l, start: m.index + m[1].length, end: m.index + m[0].length });
      if (m[0] === "") RE.lastIndex++;
    }
    out.forEach((h, i) => { h.raw = line.slice(h.end, i + 1 < out.length ? out[i + 1].start : undefined); });
    return out;
  }
  function read(text) {
    const lines = text.normalize("NFC").replace(/\r/g, "").replace(/(\d{6})\s*[-~]\s*\d{7}(?!\d)/g, "$1-*******").split("\n").filter(l => l.trim());
    const found = {}, party = { owner: {}, builder: {}, unknown: {} };
    const put = (box, key, value, line, rank = 0) => { if (value && (!box[key] || rank < box[key].rank)) box[key] = { value, line: line.trim(), rank }; };
    let role = null, cols = null;
    lines.forEach((line, n) => {
      const hs = hits(line); if (!hs.length) return;
      const next = lines[n + 1] || "", nextFree = next && !hits(next).length ? next : "";
      const valueOf = h => clean(h.raw) || (h === hs[hs.length - 1] && hs.length === 1 && (h.type === "contract" || h.type === "location") ? clean(nextFree) : "");
      for (const h of hs) if (h.type === "contract" || h.type === "location") put(found, h.type, valueOf(h), line, h.rank);
      const roles = hs.filter(h => h.type === "owner" || h.type === "builder");
      if (new Set(roles.map(h => h.type)).size === 2) { cols = [roles[0].type, roles.find(h => h.type !== roles[0].type).type]; role = null; }
      else if (roles.length) { role = roles[0].type; cols = null; }
      for (const h of roles) put(party[h.type], "self", unsign(h.raw), line, h.rank);
      for (const type of ["name", "ceo", "addr"]) {
        const same = hs.filter(h => h.type === type); if (!same.length) continue;
        const parts = same[0].raw.split("\t").map(clean).filter(Boolean);
        if (cols && same.length >= 2) same.slice(0, 2).forEach((h, i) => put(party[cols[i]], type, unsign(h.raw), line));
        else if (cols && parts.length === 2) parts.forEach((v, i) => put(party[cols[i]], type, unsign(v), line));
        else {
          const before = roles.filter(r => r.start < same[0].start).pop();
          put(party[before ? before.type : cols ? "unknown" : role || "unknown"], type, unsign(same[0].raw), line, same[0].rank);
        }
      }
    });
    const b = party.builder, u = party.unknown, o = party.owner;
    const res = {
      contract: found.contract, location: found.location,
      company: b.name || b.self || u.name, ceo: b.ceo || u.ceo, address: b.addr || u.addr, recipient: o.name || o.self || o.ceo,
    };
    for (const k in res) if (!res[k]) delete res[k];
    return res;
  }
  return { read };
})();
if (typeof module !== "undefined") module.exports = ContractReader;
