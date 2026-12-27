(()=>{
 if(location.origin!=='https://rp.tandfonline.com')return '';
 const txt=document.body?.innerText||'';
 if(/sign in to your account|log in to your account|enter your password|forgot(?:ten)? (?:your )?password|登录您的账户/i.test(txt)&&!/My Articles/i.test(txt))
   return JSON.stringify({pending:'泰勒登录已失效，请重新登录。',login:true});
 const parsed=// Read only the visible Author Dashboard. No form access, network calls or automatic actions.
(() => {
  if (location.origin !== 'https://rp.tandfonline.com' ||
      !/^\/dashboard(?:\/|$)/i.test(location.pathname)) return '';
  const tidy = s => String(s || '').replace(/[\u200b\u00ad\ufeff]/g, '').replace(/\s+/g, ' ').trim();
  const key = s => tidy(s).toLowerCase().replace(/\s*[:：]$/, '');
  const labelSets = [
    ['submission', 'submission id', 'submission number', 'manuscript id', '稿件编号', '投稿编号'],
    ['title', 'article title', 'manuscript title', '标题', '稿件标题'],
    ['journal', 'journal name', '期刊', '期刊名称'],
    ['status', 'submission status', 'current status', '状态', '稿件状态'],
    ['charges', 'actions', 'updated', 'last updated','费用','操作']
  ];
  const field = s => labelSets.findIndex(a => a.includes(key(s)));
  const papers = new Map(), conflicts = new Set();
  const idOK = s => /^\d{5,15}$/.test(s);
  const visible = e => e && e.getClientRects().length && getComputedStyle(e).visibility !== 'hidden';
  const add = fields => {
    const [number, title, publication, status] = fields.map(tidy);
    if (!idOK(number) || !title || !publication || !status ||
        title.length > 1500 || publication.length > 350 || status.length > 100 ||
        [title, publication, status].some(s => field(s) >= 0) ||
        /^(?:revise|resume|delete|view pdf|contact|loading[.…]*|[-–—])$/i.test(status)) return;
    const old = papers.get(number);
    if (old && (key(old.status) !== key(status) || key(old.title) !== key(title) || key(old.publication) !== key(publication))) conflicts.add(number);
    papers.set(number,{number,title,publication,status});
  };
  // The author's "My Articles" list renders each submission as a separate li.
  // Read its rendered summary only. Do not expand the history or activate any buttons.
  const cards = Array.from(document.querySelectorAll('li > .submission-list-item')).filter(visible);
  if (cards.length) {
    for (const card of cards) {
      const lines = (card.innerText || '').split(/[\n\t]+/).map(tidy).filter(Boolean);
      const first = lines.findIndex(t => field(t) === 0);
      let cursor = first;
      const parts = [];
      for (let k=0; k<4 && cursor>=0 && field(lines[cursor])===k; k++) {
        const start = ++cursor;
        while (cursor<lines.length && field(lines[cursor])<0) cursor++;
        parts.push(lines.slice(start,cursor).join(' '));
      }
      // CHARGES is the last column even if empty. Ignore actions such as REVISE and CONTACT.
      if (parts.length===4 && field(lines[cursor])===4) {
        const statusBox = card.querySelector('.detail.status');
        if (visible(statusBox)) {
          const label = tidy(statusBox.innerText).replace(/^(?:status|状态)\s*[:：]?\s*/i,'');
          if (label && key(label)!==key(parts[3])) conflicts.add(parts[0]);
        }
        add(parts);
      }
    }
    if (conflicts.size) return JSON.stringify({error:'稿号或状态字段存在冲突，保留上次记录。'});
    if (papers.size !== cards.length) return JSON.stringify({error:'泰勒卡片不完整或有重复，请等待加载完毕后重试。已保留上次记录。'});
    return JSON.stringify({papers:Array.from(papers.values())});
  }
  // Header + data rows, including accessible grids.
  for (const table of document.querySelectorAll('table,[role="table"],[role="grid"]')) {
    if (!visible(table)) continue;
    let cols;
    for (const row of table.querySelectorAll('tr,[role="row"]')) {
      if (!visible(row)) continue;
      const cells = Array.from(row.querySelectorAll('th,td,[role="columnheader"],[role="cell"],[role="gridcell"]'))
        .filter(visible).map(c => tidy(c.innerText));
      const labels = cells.map(field);
      if ([0,1,2,3].every(i => labels.includes(i))) cols = [0,1,2,3].map(i => labels.indexOf(i));
      else if (cols) add(cols.map(i => cells[i]));
    }
  }
  // Portal cards put a caption above each value. Stop at the next record or action area.
  // Some dashboards use inline spans, so innerText can concatenate captions and values.
  // Reconstruct only complete sets of sibling fields within a single submission card.
  const columns = new Map();
  for (const e of document.querySelectorAll('span,div,label,dt,small,strong,p,h4,h5,h6')) {
    if (e.childElementCount || !visible(e)) continue;
    const k = field(e.textContent);
    if (k < 0 || k > 3) continue;
    let column = e;
    if (!column.nextElementSibling && column.parentElement) column = column.parentElement;
    const value = column.nextElementSibling;
    if (!visible(value)) continue;
    const v = tidy(value.innerText);
    if (!v || field(v) >= 0 || (k===0 && !idOK(v))) continue;
    let parent = column.parentElement;
    for (let level=0;parent && parent!==document.body && level<5;level++,parent=parent.parentElement) {
      if (!columns.has(parent)) columns.set(parent,[[],[],[],[]]);
      columns.get(parent)[k].push(v);
    }
  }
  for (const group of columns.values()) {
    if (group.every(a=>a.length===1) && !papers.has(group[0][0])) add(group.map(a=>a[0]));
  }
  const lines = (document.body?.innerText || '').split(/[\n\t]+/).map(tidy).filter(Boolean);
  const tokens = lines.flatMap(s => {
    const m = /^(.{2,25}?)\s*[:：]\s*(.+)$/.exec(s);
    return m && field(m[1]) >= 0 ? [m[1],m[2]] : [s];
  });
  for (let i=0; i<tokens.length; i++) {
    if (field(tokens[i]) !== 0) continue;
    if ([1,2,3].every(j=>field(tokens[i+j])===j)) {
      // Some layouts group the four captions together, followed by the values.
      const skip = field(tokens[i+4])===4 ? 5 : 4;
      if (idOK(tokens[i+skip]) && !papers.has(tokens[i+skip])) add(tokens.slice(i+skip,i+skip+4));
      continue;
    }
    if (!idOK(tokens[i+1])) continue;
    let p = [tokens[i+1]], j=i+2;
    for (let k=1;k<=3;k++) {
      if (field(tokens[j])!==k) break;
      const start=++j;
      while (j<tokens.length && field(tokens[j])<0 && j-start<12) {
        if (k===3 && (j>start || /^(revise|resume|delete|contact|view pdf)$/i.test(tokens[j]))) break;
        j++;
      }
      p.push(tokens.slice(start,j).join(' '));
    }
    if (p.length===4) add(p);
  }
  if (conflicts.size) return JSON.stringify({error:'同一稿号出现冲突，请核对官网，本次未更新。'});
  return papers.size ? JSON.stringify({papers:Array.from(papers.values())}) : '';
})();
 return parsed||JSON.stringify({pending:'泰勒未返回可识别的稿件列表，请检查官网登录状态。'});
})()