// Page side of the agent. Runs in the private "Saarthi" content world: it shares
// the DOM with the page but none of its globals. Every public function returns a
// JSON string (or a promise of one).
(function () {
  'use strict';
  if (window.__Saarthi && window.__Saarthi.version === 1) return;

  const OVERLAY_ID = '__saarthi_overlay';
  const docToken = Math.random().toString(36).slice(2);
  const refs = new Map();          // "ref_N" -> WeakRef<Element>
  const refOf = new WeakMap();     // Element -> "ref_N"
  const wasPassword = new WeakSet(); // still secret after a "show password" toggle
  let nextRef = 1;
  let mutations = 0;
  let lastMutation = performance.now();
  // When the last file or answer from a server came in.
  let lastLoad = performance.now();
  try { new PerformanceObserver(() => { lastLoad = performance.now(); }).observe({ type: 'resource' }); } catch (e) { /* the quiet time of the page still counts */ }

  // ---- Mutation tracking -------------------------------------------------
  const isOverlay = n => n.id === OVERLAY_ID;
  const observer = new MutationObserver(list => {
    for (const m of list) {
      if (isOverlay(m.target) || m.attributeName === 'inputmode') continue;
      if (m.type === 'childList' && [...m.addedNodes, ...m.removedNodes].every(isOverlay)) continue;
      mutations++;
      lastMutation = performance.now();
      return;
    }
  });
  const observed = new WeakSet();
  function observe(root) {
    if (observed.has(root)) return;
    observed.add(root);
    observer.observe(root, { childList: true, subtree: true, attributes: true, characterData: true });
  }
  observe(document);

  // ---- DOM helpers -------------------------------------------------------
  const tagOf = el => el.tagName.toLowerCase();
  const styleOf = el => el.ownerDocument.defaultView.getComputedStyle(el);
  const clean = (s, max = 100) => {
    const t = (s || '').replace(/\s+/g, ' ').trim();
    return t.length > max ? t.slice(0, max - 1) + '…' : t;
  };
  const quote = s => JSON.stringify(s);
  // Up through slots, shadow roots and same-origin frames.
  function parentOf(el) {
    let n = el.assignedSlot || el.parentNode;
    if (n && n.nodeType === 11) n = n.host;
    if (n && n.nodeType === 9) { try { n = n.defaultView.frameElement; } catch (e) { n = null; } }
    return n && n.nodeType === 1 ? n : null;
  }
  function closest(el, test) {
    for (let n = el; n; n = parentOf(n)) if (test(n)) return n;
    return null;
  }
  const contains = (a, b) => !!closest(b, n => n === a);
  function frameDoc(el) { try { return el.contentDocument; } catch (e) { return null; } }

  // What is drawn inside a node: a web component shows its shadow tree, and a slot shows what was put into it.
  function drawn(n) {
    if (n.nodeType === 1 && tagOf(n) === 'slot') { const given = n.assignedNodes(); if (given.length) return given; }
    return (n.shadowRoot || n).childNodes;
  }

  // ---- Classification ----------------------------------------------------
  const INTERACTIVE_ROLES = new Set(['button', 'link', 'checkbox', 'radio', 'switch', 'tab', 'menuitem', 'menuitemcheckbox',
    'menuitemradio', 'option', 'textbox', 'searchbox', 'combobox', 'slider', 'spinbutton', 'treeitem']);
  const LANDMARKS = { nav: 'navigation', main: 'main', header: 'banner', footer: 'contentinfo', form: 'form' };
  const LANDMARK_ROLES = new Set(['navigation', 'main', 'banner', 'contentinfo', 'form', 'region', 'search', 'dialog', 'alertdialog', 'complementary']);
  const BUTTON_TYPES = new Set(['button', 'submit', 'reset', 'image', 'file', 'color']);

  const editable = el => { const v = el.getAttribute('contenteditable'); return v !== null && v !== 'false'; };

  function roleOf(el) {
    const tag = tagOf(el);
    const role = (el.getAttribute('role') || '').toLowerCase().split(' ')[0];
    if (tag === 'input') {
      const t = (el.type || 'text').toLowerCase();
      if (role === 'switch' || role === 'combobox') return role;
      if (t === 'checkbox' || t === 'radio') return t;
      return BUTTON_TYPES.has(t) ? 'button' : t === 'range' ? 'slider' : 'textbox';
    }
    if (tag === 'select') return 'combobox';
    if (tag === 'textarea') return 'textbox';
    if (role && role !== 'presentation' && role !== 'none') return role;
    if (tag === 'a' && el.hasAttribute('href')) return 'link';
    if (tag === 'button' || tag === 'summary') return 'button';
    if (editable(el)) return 'textbox';
    if (tag === 'img') return 'image';
    if (tag === 'iframe' || tag === 'frame') return 'iframe';
    if (/^h[1-6]$/.test(tag)) return 'heading';
    if (LANDMARKS[tag]) return LANDMARKS[tag];
    if (tag === 'section' && el.hasAttribute('aria-label')) return 'region';
    if (tag === 'ul' || tag === 'ol') return 'list';
    if (tag === 'li') return 'listitem';
    return '';
  }

  function natively(el) {
    const tag = tagOf(el);
    if (tag === 'input') return el.type !== 'hidden';
    if (['button', 'select', 'textarea', 'summary'].includes(tag) || (tag === 'a' && el.hasAttribute('href'))) return true;
    if (editable(el) || INTERACTIVE_ROLES.has(roleOf(el)) || el.hasAttribute('onclick')) return true;
    const ti = el.getAttribute('tabindex');
    return ti !== null && parseInt(ti, 10) >= 0;
  }
  function isInteractive(el) {
    if (natively(el)) return true;
    if (el.ownerSVGElement || styleOf(el).cursor !== 'pointer') return false;
    if (!textOf(el)) return false;
    // The cursor is inherited: only the outermost pointer element counts.
    const p = parentOf(el);
    return !(p && styleOf(p).cursor === 'pointer') && !closest(p, n => n && natively(n));
  }

  // Text of an element without the contents of controls inside it.
  function textOf(el) {
    let out = '';
    (function walk(n) {
      if (out.length > 400) return;
      for (const c of drawn(n)) {
        if (c.nodeType === 3) out += c.nodeValue;
        else if (c.nodeType === 1 && !/^(select|textarea|script|style|noscript|template)$/.test(tagOf(c))) {
          if (tagOf(c) === 'img') out += ' ' + (c.alt || '') + ' ';
          else { out += ' '; walk(c); out += ' '; }
        }
      }
    })(el);
    return clean(out);
  }

  function nameOf(el) {
    const aria = clean(el.getAttribute('aria-label'));
    if (aria) return aria;
    const by = el.getAttribute('aria-labelledby');
    if (by) {
      const root = el.getRootNode();
      const t = clean(by.split(/\s+/).map(id => { const e = root.getElementById && root.getElementById(id); return e ? textOf(e) : ''; }).join(' '));
      if (t) return t;
    }
    const tag = tagOf(el);
    if (tag === 'input' && BUTTON_TYPES.has(el.type)) {
      const v = clean(el.value || el.alt || el.title || (el.type === 'submit' ? 'Submit' : el.type === 'reset' ? 'Reset' : ''));
      if (v) return v;
    }
    if (el.labels && el.labels.length) {
      const t = clean([...el.labels].map(textOf).join(' '));
      if (t) return t;
    }
    const attr = clean(el.getAttribute('placeholder') || el.getAttribute('alt') || el.getAttribute('title'));
    if (attr) return attr;
    if (['input', 'select', 'textarea'].includes(tag) || editable(el)) return clean(el.getAttribute('name'));
    if (tag === 'button' || (tag === 'a' && el.hasAttribute('href')) || roleOf(el) === 'button') return textOf(el) || hintOf(el);
    if (['iframe', 'form', 'ul', 'ol', 'li', 'nav', 'main', 'header', 'footer', 'section'].includes(tag) || LANDMARK_ROLES.has(roleOf(el))) return '';
    return textOf(el);
  }

  // What an icon-only control says about itself outside its text: svg title, then name, id and class words.
  const NOISE = /^(btn|button|icon|ico|svg|primary|secondary|link|wrapper|container|inner|outer|small|large|medium|sm|md|lg|xs|xl|round|rounded|flex|grid|block|inline|hidden|active|disabled|focus|hover|text|bg|css|js|ui|the|item|root|base|default|left|right|top|bottom|center|class|col|row|fa|fas|far|fab|mdi|material|symbol|symbols|clickable|action|cta)$/;
  function hintOf(el) {
    if (textOf(el)) return '';
    const title = el.querySelector('svg > title, title');
    if (title && clean(title.textContent)) return clean(title.textContent);
    const inner = el.querySelector('[aria-label], [title]');
    if (inner) return clean(inner.getAttribute('aria-label') || inner.getAttribute('title'));
    const icons = [...el.querySelectorAll('i, span, svg, use')].slice(0, 4).map(n => (n.getAttribute('class') || '') + ' ' + (n.getAttribute('href') || '').replace(/^.*#/, ''));
    const raw = [el.getAttribute('name'), el.id, el.getAttribute('data-testid'), el.getAttribute('class'), ...icons].filter(Boolean).join(' ');
    const out = new Set();
    for (const w of raw.replace(/([a-z])([A-Z])/g, '$1 $2').toLowerCase().split(/[^\p{L}\d]+/u)) {
      // Generated class names contain digits or no vowels.
      if (w.length > 2 && w.length < 16 && !/\d/.test(w) && /[aeiouy]|[^a-z]/.test(w) && !NOISE.test(w)) out.add(w);
    }
    return clean([...out].slice(0, 4).join(' '), 40);
  }

  function isSensitive(el) {
    if (!el || el.nodeType !== 1) return false;
    if (tagOf(el) === 'input') {
      if (el.type === 'password') { wasPassword.add(el); return true; }
      if (el.type !== 'hidden' && (BUTTON_TYPES.has(el.type) || el.type === 'checkbox' || el.type === 'radio')) return false;
    } else if (!['textarea', 'select'].includes(tagOf(el)) && !editable(el)) return false;
    if (wasPassword.has(el)) return true;
    // Dots in place of letters, drawn by style; and a row of boxes for one digit each.
    if (!/^(none|)$/.test(styleOf(el).webkitTextSecurity || '')) return true;
    if (el.maxLength === 1 && (/^(tel|number)$/.test(el.type) || /numeric|decimal/.test(el.getAttribute('inputmode') || '')) && codeBoxes(el).length >= 4) return true;
    const ac = (el.getAttribute('autocomplete') || '').toLowerCase().split(/\s+/);
    if (ac.some(a => /^(cc-.*|one-time-code|current-password|new-password)$/.test(a))) return true;
    if (/pass(word|wd)|cvv|cvc|card.?num|otp|one.?time/i.test((el.getAttribute('name') || '') + ' ' + el.id)) return true;
    const says = nameOf(el) + ' | ' + (el.placeholder || '');
    if (/पासवर्ड|ओटीपी|गुप्त/.test(says)) return true;
    // In India "PIN" is also the postal code.
    if (/\b(upi|atm|mpin|t?pin)\b/i.test(says) && /\bm?t?pin\b/i.test(says) && !/pin ?code|postal|zip|area|city|deliver|locality/i.test(says + ' ' + (el.getAttribute('name') || '') + ' ' + el.id)) return true;
    return /\b(password|passcode|otp|cvv|cvc|card number|one[- ]time|(verification|security) code)\b/i.test(says);
  }

  function isHumanCheck(el) {
    return !!closest(el, n => {
      if (/^i?frame$/.test(tagOf(n)) && /recaptcha|hcaptcha|challenges\.cloudflare|turnstile|arkoselabs|funcaptcha/i.test((n.getAttribute('src') || '') + ' ' + (n.title || ''))) return true;
      if (n.matches('.g-recaptcha, .h-captcha, .cf-turnstile, #cf-turnstile, [data-hcaptcha-widget-id]')) return true;
      return /^(input|textarea)$/.test(tagOf(n)) && /captcha/i.test([n.name, n.id, n.placeholder, n.getAttribute('aria-label')].join(' '));
    });
  }

  // ---- Refs --------------------------------------------------------------
  function refFor(el) {
    let r = refOf.get(el);
    if (!r) {
      const was = { tag: tagOf(el), role: roleOf(el), words: plainName(el) }, k = was.tag + '|' + was.role + '|' + was.words;
      const old = was.words && refByName.get(k), before = old && refs.get(old).deref();
      // Two of a kind on the page at once: never guess which one came back.
      if (before && before.isConnected) alike.add(k);
      if (old && !alike.has(k)) r = old;
      else {
        r = 'ref_' + nextRef++;
        if (was.words) { firstName.set(r, was); refByName.set(k, r); }
      }
      refOf.set(el, r); refs.set(r, new WeakRef(el));
    }
    return r;
  }
  const refByName = new Map(), alike = new Set();
  const firstName = new Map();     // "ref_N" -> what the control was when the model first saw it
  // Without a count at the end: filters write "Black (12)" and change the number with each choice.
  const plainName = el => (nameOf(el) || textOf(el)).replace(/\s*\(?\d[\d,.]*\+?\)?$/, '');
  // Many pages redraw a list after each choice. The same control, drawn again, keeps its ref if there is exactly one like it.
  function drawnAgain(ref) {
    const was = firstName.get(ref);
    if (!was) return null;
    const same = [...document.querySelectorAll(was.tag)].filter(el => {
      const r = el.getBoundingClientRect();
      return r.width > 0 && r.height > 0 && roleOf(el) === was.role && isInteractive(el) && plainName(el) === was.words;
    });
    if (same.length !== 1) return null;
    refs.set(ref, new WeakRef(same[0]));
    return same[0];
  }
  function byRef(ref) {
    const w = refs.get(String(ref));
    const el = w && w.deref();
    return el && el.isConnected ? el : drawnAgain(String(ref));
  }
  const STALE = { ok: false, error: 'stale ref, call read_page again' };
  const HUMAN = { ok: false, error: 'this is a human check; ask the user to complete it' };
  const SECRET = { ok: false, error: 'sensitive field; the user must type this themselves' };

  // ---- Geometry ----------------------------------------------------------
  // Offset of the element's frame relative to the top document.
  function frameOffset(el) {
    let x = 0, y = 0, win = el.ownerDocument.defaultView;
    while (win && win !== window) {
      const f = win.frameElement;
      if (!f) break;
      const r = f.getBoundingClientRect();
      x += r.left + f.clientLeft; y += r.top + f.clientTop;
      win = win.parent;
    }
    return { x, y };
  }
  function rect(el) {
    const vw = el.ownerDocument.defaultView.innerWidth, vh = el.ownerDocument.defaultView.innerHeight;
    // A wrapped inline link's bounding-box centre can miss it: use the first visible fragment.
    let r = [...el.getClientRects()].find(q => q.width >= 1 && q.height >= 1 && q.bottom > 0 && q.top < vh && q.right > 0 && q.left < vw) || el.getBoundingClientRect();
    const o = frameOffset(el);
    return { x: r.left + o.x, y: r.top + o.y, w: r.width, h: r.height };
  }
  const centre = el => { const r = rect(el); return { x: Math.round(r.x + r.w / 2), y: Math.round(r.y + r.h / 2) }; };

  function hitAt(x, y) {
    let root = document, hit = null;
    for (let i = 0; i < 20; i++) {
      const inner = root.elementFromPoint(x, y);
      if (!inner || inner === hit) break;
      hit = inner;
      if (hit.shadowRoot) { root = hit.shadowRoot; continue; }
      const doc = /^i?frame$/.test(tagOf(hit)) && frameDoc(hit);
      if (!doc) break;
      const r = hit.getBoundingClientRect();
      x -= r.left + hit.clientLeft; y -= r.top + hit.clientTop;
      root = doc;
    }
    return hit;
  }

  const actionable = el => closest(el, n => isInteractive(n) || tagOf(n) === 'label') || el;
  const label = el => (roleOf(el) || 'element') + ' ' + quote(nameOf(el) || textOf(el));

  function coveredBy(el) {
    const c = centre(el);
    const hit = hitAt(c.x, c.y);
    if (!hit || contains(el, hit)) return null;
    const lab = closest(hit, n => tagOf(n) === 'label');
    if (lab && lab.control === el) return null;
    if (contains(hit, el) && styleOf(el).pointerEvents === 'none') return null;
    const top = actionable(hit);
    if (isInteractive(top)) return label(top) + ' [' + refFor(top) + ']';
    const box = closest(hit, n => ['fixed', 'absolute', 'sticky'].includes(styleOf(n).position)) || hit;
    const button = [...box.querySelectorAll('button, a[href], [role=button]')].find(visible);
    return label(box) + (button ? ', which contains ' + label(button) + ' [' + refFor(button) + ']' : '');
  }
  function visible(el) {
    const s = styleOf(el), r = el.getBoundingClientRect();
    return s.display !== 'none' && s.visibility !== 'hidden' && r.width > 0 && r.height > 0;
  }

  // Seen by the user: with a size, and not see-through itself or through what holds it.
  function seen(el) {
    const r = el.getBoundingClientRect();
    if (r.width < 4 || r.height < 4 || !visible(el)) return false;
    for (let n = el, i = 0; n && n.nodeType === 1 && i < 3; n = parentOf(n), i++) if (parseFloat(styleOf(n).opacity) === 0) return false;
    return !/rect\(0|inset\(50%|inset\(100%/.test(styleOf(el).clip + ' ' + styleOf(el).clipPath);
  }

  // A drawn menu keeps its real field unseen, or a few pixels wide, inside the box people press.
  function menuBox(el) {
    if (tagOf(el) !== 'input' || roleOf(el) !== 'combobox') return null;
    const size = el.getBoundingClientRect();
    if (parseFloat(styleOf(el).opacity) !== 0 && size.width >= 8 && size.height >= 8) return null;
    for (let i = 0, n = el; i < 5 && (n = parentOf(n)); i++) {
      const r = n.getBoundingClientRect();
      if (r.width >= 40 && r.height >= 16) return visible(n) ? n : null;
    }
    return null;
  }
  // The short text that stands before a box: its label, when the page does not link the two.
  function labelBefore(box) {
    for (let i = 0, n = box; i < 5 && n; i++, n = parentOf(n)) {
      for (let p = n.previousElementSibling; p; p = p.previousElementSibling) {
        const r = p.getBoundingClientRect();
        const s = r.width > 1 && r.height > 1 ? textOf(p) : '';
        if (s) return s.length <= 40 ? s : '';
      }
    }
    return '';
  }

  // ---- Tree --------------------------------------------------------------
  // A long name is cut, often just before the price.
  function cutPrices(el, name) {
    const full = (el.textContent || '').replace(/\s+/g, ' ');
    if (full.length <= 100 || full.length > 3000) return '';
    return [...new Set(full.match(/(?:[₹$€£¥]|\b(?:rs\.?|inr|usd|eur|gbp)) ?\d[\d.,]*\d|[₹$€£¥] ?\d/gi) || [])].filter(p => !name.includes(p)).slice(0, 3).join(' | ');
  }
  // Fields a form refused to send. The browser shows its reason in a bubble that is not part of the page.
  const refused = new WeakSet();
  document.addEventListener('invalid', e => { const t = e.composedPath()[0]; if (t && t.nodeType === 1) refused.add(t); }, true);
  // Why the page does not accept what is in a field; null when it does, or has not said so.
  function rejected(el) {
    const aria = el.getAttribute('aria-invalid');
    if (!(aria && aria !== 'false') && !(refused.has(el) && el.validity && !el.validity.valid)) return null;
    const ids = (el.getAttribute('aria-errormessage') || el.getAttribute('aria-describedby') || '').split(/\s+/).filter(Boolean);
    const said = clean(ids.map(id => { const n = el.ownerDocument.getElementById(id); return n ? textOf(n) : ''; }).join(' '), 120);
    return said || clean(el.validationMessage || '', 120);
  }
  function formErrors() {
    const out = [];
    for (const el of document.querySelectorAll('input, select, textarea, [aria-invalid]')) {
      const why = out.length < 8 && visible(el) ? rejected(el) : null;
      if (why !== null) out.push(label(el) + ' [' + refFor(el) + ']' + (why ? ': ' + why : ''));
    }
    return { ok: true, text: out.join('\n') };
  }

  function describeLine(el, role, interactive) {
    const box = menuBox(el);
    const name = nameOf(el) || (box ? labelBefore(box) : '');
    let line = role || 'clickable';
    if (name) line += ' ' + quote(name);
    if (role === 'heading') line += ' level=' + (el.getAttribute('aria-level') || tagOf(el).slice(1));
    // A field that cannot be seen cannot be pressed either; its box can.
    if (interactive || role === 'iframe') line += ' [' + refFor(box && parseFloat(styleOf(el).opacity) === 0 ? box : el) + ']';
    if (role === 'link' && el.getAttribute('href')) line += ' href=' + quote(clean(el.getAttribute('href'), 200));
    if (isHumanCheck(el)) line += ' human-check';
    if (role === 'textbox' || role === 'searchbox' || role === 'combobox' || role === 'slider' || role === 'spinbutton') {
      const raw = tagOf(el) === 'select' ? (el.selectedOptions[0] || {}).text : 'value' in el ? el.value || (box ? textOf(box) : '') : editable(el) ? el.textContent : '';
      if (isSensitive(el)) line += ' sensitive filled=' + (raw ? 'yes' : 'no');
      else if (raw) line += ' value=' + quote(clean(raw));
    }
    if (tagOf(el) === 'input' && (WANTS[el.type] || /^(file|email|tel|url)$/.test(el.type))) line += ' type=' + el.type + (WANTS[el.type] ? ' wants=' + quote(WANTS[el.type]) : '');
    if (/^(input|textarea|select)$/.test(tagOf(el))) {
      if (el.required || el.getAttribute('aria-required') === 'true') line += ' required';
      for (const a of ['min', 'max', 'step']) if (tagOf(el) === 'input' && el.getAttribute(a)) line += ' ' + a + '=' + clean(el.getAttribute(a), 30);
      const bad = rejected(el);
      if (bad !== null) line += ' invalid' + (bad ? '=' + quote(bad) : '');
    }
    const cost = role === 'link' || role === 'button' ? cutPrices(el, name) : '';
    if (cost) line += ' price=' + quote(cost);
    if (el.checked === true || el.getAttribute('aria-checked') === 'true') line += ' checked' + (el.defaultChecked === true ? ' (by the page)' : '');
    if (el.getAttribute('aria-selected') === 'true') line += ' selected';
    if (el.getAttribute('aria-expanded')) line += ' expanded=' + el.getAttribute('aria-expanded');
    if (el.disabled || el.getAttribute('aria-disabled') === 'true') line += ' disabled';
    return line;
  }

  // Sites open sheets inside a container that is marked aria-hidden, or that has no size and clips. What is drawn on top
  // of the screen wins over such marks. `layers` are the parts to show; `shownAnyway` are marked elements inside them.
  let layers = new Set(), shownAnyway = new Set();
  const marked = el => {
    if (el.getAttribute('aria-hidden') === 'true') return true;
    const r = el.getBoundingClientRect();
    return (r.width < 1 || r.height < 1) && styleOf(el).overflow !== 'visible';
  };
  function findLayers() {
    layers = new Set(); shownAnyway = new Set();
    const hits = new Set();
    for (let i = 1; i < 6; i++) for (let j = 1; j < 10; j++) hits.add(hitAt(innerWidth * i / 6, innerHeight * j / 10));
    for (const hit of hits) {
      if (!hit || hit.id === OVERLAY_ID) continue;
      const chain = [];
      for (let n = hit; n; n = parentOf(n)) chain.push(n);
      const outer = chain.findLastIndex(marked);
      if (outer < 0) continue;
      // Only the floating part, not the page behind it. Without one, the whole marked element if it can be operated.
      let at = chain.slice(0, outer + 1).findLastIndex(n => styleOf(n).position === 'fixed');
      if (at < 0) {
        if (!chain[outer].querySelector('a[href], button, input, select, textarea, [role=button], [tabindex]')) continue;
        at = outer;
      }
      layers.add(chain[at]);
      for (const n of chain.slice(0, at + 1)) if (marked(n)) shownAnyway.add(n);
    }
  }

  // Returns [{ line, kids }]; an element with no role of its own hands back its children.
  function build(node, all, inControl) {
    const out = [];
    const kids = drawn(node);
    if (node.shadowRoot) observe(node.shadowRoot);
    for (const c of kids) {
      if (c.nodeType === 3) {
        const t = clean(c.nodeValue, 500);
        if (all && !inControl && t && node.nodeType === 1 && styleOf(node).visibility !== 'hidden') out.push({ line: 'text ' + quote(t), kids: [] });
      } else if (c.nodeType === 1) out.push(...element(c, all, inControl));
    }
    return out;
  }
  function element(el, all, inControl) {
    const tag = tagOf(el);
    if (el.id === OVERLAY_ID || /^(script|style|noscript|template|head|option|optgroup)$/.test(tag)) return [];
    const s = styleOf(el);
    if (s.display !== 'none' && s.visibility !== 'hidden' && !el.hasAttribute('inert') && !el.disabled && menuBox(el)) return [{ line: describeLine(el, 'combobox', true), kids: [] }];
    // A drawn tick box keeps the real one unseen; its label is what people press.
    const tick = tag === 'label' && el.control;
    if (tick && /^(checkbox|radio)$/.test(tick.type) && !seen(tick) && s.display !== 'none' && s.visibility !== 'hidden' && !marked(el) && el.getBoundingClientRect().width > 0)
      return [{ line: describeLine(tick, roleOf(tick), true).replace(/\[ref_\d+\]/, '[' + refFor(el) + ']'), kids: build(el, all, true).filter(k => /^link /.test(k.line)) }];
    if (s.display === 'none' || parseFloat(s.opacity) === 0 || el.hasAttribute('inert')) return [];
    if (marked(el) && !shownAnyway.has(el)) return [...layers].filter(l => l !== el && contains(el, l)).flatMap(l => element(l, all, inControl));
    const r = el.getBoundingClientRect();
    const empty = r.width < 1 || r.height < 1;
    const role = roleOf(el);
    const interactive = isInteractive(el);
    const shown = !empty && s.visibility !== 'hidden';

    if (role === 'iframe') {
      if (!shown) return [];
      const doc = frameDoc(el);
      if (!doc || !doc.body) return [{ line: describeLine(el, role, true) + ' cross-origin', kids: [] }];
      observe(doc);
      return [{ line: describeLine(el, role, true), kids: build(doc.body, all, false) }];
    }
    if (tag === 'select' && shown) {
      const opts = [...el.options];
      const lines = opts.slice(0, 30).map(o => ({ line: 'option ' + quote(clean(o.text)) + (o.selected ? ' selected' : ''), kids: [] }));
      if (opts.length > 30) lines.push({ line: 'text ' + quote((opts.length - 30) + ' more options'), kids: [] });
      return [{ line: describeLine(el, role, true), kids: isSensitive(el) ? [] : lines }];
    }
    if (tag === 'textarea' || tag === 'input') return shown && interactive ? [{ line: describeLine(el, role, true), kids: [] }] : [];

    const named = interactive || role === 'heading';
    const kidsOut = build(el, all, inControl || named);
    if (!shown) return kidsOut;
    if (named) return [{ line: describeLine(el, role, interactive), kids: kidsOut }];
    if (role === 'image') return all && !inControl ? [{ line: describeLine(el, role, false), kids: [] }] : [];
    if (LANDMARKS[tag] === role && role || LANDMARK_ROLES.has(role)) return kidsOut.length ? [{ line: describeLine(el, role, false), kids: kidsOut }] : [];
    if (all && role && !inControl && kidsOut.length) return [{ line: role, kids: kidsOut }];
    return kidsOut;
  }

  const NS = { version: 1 };
  // A label cut in the middle of an emoji leaves half a character, and then the app cannot read any of the answer.
  // Text in the invisible tag characters is never seen by the user, and only the app writes <system-reminder>.
  const pack = v => JSON.stringify(v, (k, x) => typeof x === 'string' ? x.replace(/[\u{E0000}-\u{E007F}]/gu, '').replace(/<(\/?\s*system-reminder)/gi, '‹$1') : x)
    .replace(/\\(?:ud[89a-f][0-9a-f]{2}|.)/g, m => /^\\ud[89a-f]/.test(m) ? '\ufffd' : m);
  const json = fn => (...args) => {
    try {
      const v = fn(...args);
      return v && typeof v.then === 'function' ? v.then(pack, e => pack({ ok: false, error: String(e) })) : pack(v);
    } catch (e) { return pack({ ok: false, error: String(e) }); }
  };

  // Lines the model has already been given, to tell what is new after an action.
  const given = new Set();
  // Filters change the count behind every choice. That alone is not news.
  const news = line => line.replace(/ \(\d[\d,.]*\)(?=")/g, '');
  function changes(maxChars, skipRef) {
    findLayers();
    const out = [];
    let size = 0, more = 0;
    (function walk(list) {
      for (const n of list) {
        const m = / \[(ref_\d+)\]/.exec(n.line);
        if ((m || n.line.startsWith('heading ')) && !given.has(news(n.line))) {
          if (size + n.line.length < maxChars) { size += n.line.length + 1; given.add(news(n.line)); if (!m || m[1] !== skipRef) out.push(n.line); } else more++;
        }
        walk(n.kids);
      }
    })(document.body ? build(document.body, false, false) : []);
    if (more) out.push('(' + more + ' more; use read_page or find)');
    return { ok: true, text: out.join('\n') };
  }

  function readPage(opts) {
    const { filter = 'interactive', depth = 15, refId = null, maxChars = 20000 } = opts || {};
    let nodes;
    findLayers();
    if (refId) {
      const el = byRef(refId);
      if (!el) return STALE;
      nodes = element(el, filter === 'all', false);
    } else nodes = document.body ? build(document.body, filter === 'all', false) : [];
    const vv = window.visualViewport;
    const lines = ['document ' + quote(clean(document.title)) + ' url=' + location.href + ' scroll=' + Math.round(scrollY) + '/' +
      Math.round(document.documentElement.scrollHeight) + ' viewport=' + Math.round(vv.width) + 'x' + Math.round(vv.height)];
    let cut = 0;
    (function print(list, level) {
      for (const n of list) {
        if (level > depth) { cut++; continue; }
        lines.push('  '.repeat(level) + n.line);
        print(n.kids, level + 1);
      }
    })(nodes, 1);
    if (cut) lines.push('(' + cut + ' deeper subtrees not shown; raise depth or pass a ref_id)');
    let tree = lines.join('\n');
    if (tree.length > maxChars) {
      const total = tree.length;
      tree = tree.slice(0, tree.lastIndexOf('\n', maxChars)) + '\n(cut at ' + maxChars + ' of ' + total + ' characters; for the rest use find, a ref_id, or a larger max_chars)';
    }
    if (!opts.quiet) for (const l of tree.split('\n')) given.add(news(l.trim()));
    return { ok: true, tree };
  }

  // ---- Risk --------------------------------------------------------------
  // Latin-script words need word boundaries; other scripts are matched anywhere, because they join suffixes or have no spaces.
  const words = (latin, other) => new RegExp('(?<![\\p{L}\\p{N}])(?:' + latin + ')(?![\\p{L}\\p{N}])|' + other, 'iu');
  const RISK = [
    ['purchase', words(
      'pay|buy|place order|order now|checkout|check out|subscribe|confirm (?:order|purchase|payment)|book now|purchase|complete (?:order|purchase|payment)|' +
      'bhugtan|kharid(?:e|en|o|iye)|abhi khariden|order karen|pay karen|vaanga|konu(?:golu)?|' +
      'pagar|comprar(?: ahora| agora)?|realizar (?:pedido|pago|pagamento)|finalizar (?:compra|pedido)|suscribirse|reservar ahora|assinar|fechar pedido|' +
      'payer|acheter|commander maintenant|(?<=^|\\| )commander(?= \\||$)|passer (?:la )?commande|valider (?:la commande|le paiement)|s[’\']abonner|réserver maintenant|' +
      'bezahlen|(?<=^|\\| )zahlen(?= \\||$)|kaufen|jetzt (?:kaufen|bestellen|buchen|bezahlen)|zahlungspflichtig bestellen|zur kasse|abonnieren|' +
      'bayar|beli(?: sekarang)?|pesan sekarang|buat pesanan|berlangganan',
      'भुगतान|खरीद|ख़रीद|ऑर्डर कर|पे करें|सब्सक्राइब|बुक करें|पैसे दें|देय द्या|पेमेंट कर|विकत घ्या|পেমেন্ট|পরিশোধ|কিনুন|অর্ডার করুন|ચૂકવ|ચુકવ|ખરીદ|ਭੁਗਤਾਨ|ਖਰੀਦ|ਖ਼ਰੀਦ|' +
      'பணம் செலுத்|வாங்கு|வாங்க|ஆர்டர் செய்|చెల్లించ|కొనండి|కొనుగోలు|ఆర్డర్ చేయ|ಪಾವತಿ|ಖರೀದಿ|ಆರ್ಡರ್ ಮಾಡ|പണമടയ്ക്|വാങ്ങുക|വാങ്ങൂ|ഓർഡർ ചെയ്യ|ادائیگی|خریدیں|' +
      'ادفع|الدفع|شراء|اشتر|إتمام الطلب|تأكيد الطلب|اشترك|支払|購入|注文する|注文を確定|レジに進む|予約する|申し込む|결제|구매|주문하기|구독하기|예약하기|支付|付款|购买|購買|提交订单|提交訂單|下单|结算|結帳|订阅')],
    ['send', words(
      'send|post|publish|tweet|reply|submit (?:review|comment)|bhej(?:e|en|o|iye)|jawab den|anuppu|' +
      'enviar|publicar|responder|envoyer|publier|répondre|senden|absenden|veröffentlichen|antworten|posten|kirim|terbitkan|balas|unggah',
      'भेजें|भेजे|भेजो|पोस्ट कर|प्रकाशित|जवाब दें|पाठवा|পাঠান|পোস্ট করুন|મોકલો|ਭੇਜੋ|அனுப்பு|பதிவிடு|పంపు|పంపండి|పోస్ట్ చేయ|ಕಳುಹಿಸ|അയയ്ക്കുക|അയക്കുക|بھیجیں|' +
      'إرسال|أرسل|ارسل|نشر|送信|投稿|公開する|返信|보내기|전송|게시|답글|发送|發送|发布|發佈|回复|回覆|发表')],
    ['delete', words(
      'delete|remove|cancel (?:order|subscription|booking)|deactivate|close account|unsubscribe|hata(?:e|en|o|iye)|mitaye?n|khata band|' +
      'eliminar|borrar|cancelar (?:pedido|suscripción|reserva|assinatura)|excluir|apagar|remover|desactivar|desativar|' +
      'supprimer|annuler (?:la )?(?:commande|réservation)|désactiver|se désabonner|löschen|entfernen|konto schließen|(?:bestellung|buchung) stornieren|kündigen|' +
      'hapus|batalkan (?:pesanan|langganan)|nonaktifkan',
      'हटाएं|हटाएँ|हटाए|हटाओ|मिटाएं|मिटाएँ|डिलीट|रद्द कर|खाता बंद|काढून टाका|हटवा|মুছুন|মুছে ফেল|বাতিল করুন|કાઢી નાખ|ડિલીટ|ਮਿਟਾਓ|ਹਟਾਓ|நீக்கு|ரத்து செய்|తొలగించ|రద్దు చేయ|ಅಳಿಸ|ತೆಗೆದುಹಾಕ|ഇല്ലാതാക്ക|നീക്കം ചെയ്യ|حذف|' +
      'إلغاء (?:الطلب|الاشتراك|الحجز)|إغلاق الحساب|削除|退会|解約|注文をキャンセル|삭제|탈퇴|주문 취소|구독 취소|删除|刪除|注销|註銷|取消订单|取消訂單')],
    ['account', words(
      'change password|update (?:email|phone)|sign out everywhere|i agree|accept (?:terms|all)|agree and continue|password badl(?:e|en)|sahmat h(?:u|oon)|' +
      'cambiar contraseña|acepto|aceptar (?:los )?términos|alterar senha|aceito|aceitar (?:os )?termos|changer (?:le|de) mot de passe|j[’\']accepte|accepter les conditions|' +
      'passwort ändern|ich stimme zu|bedingungen akzeptieren|ubah kata sandi|saya setuju|setujui',
      'पासवर्ड बदल|सहमत हूं|सहमत हूँ|शर्तें स्वीकार|स्वीकार करता|সম্মত|પાસવર્ડ બદલ|સંમત|ਸਹਿਮਤ|ஒப்புக்கொள்|கடவுச்சொல்லை மாற்று|అంగీకరిస్తున్నాను|ಒಪ್ಪುತ್ತೇನೆ|സമ്മതിക്കുന്നു|' +
      'تغيير كلمة المرور|أوافق|موافق على|パスワードを変更|同意する|同意して|비밀번호 변경|동의합니다|동의하고|修改密码|修改密碼|我同意|同意并|同意並')]
  ];
  // A path segment of up to three words naming a payment or removal step: /checkout, /place-order, /payment_confirm.php.
  // Longer segments are article slugs such as /how-to-delete-a-file.
  const RISKY_WORDS = { checkout: 'purchase', payment: 'purchase', payments: 'purchase', pay: 'purchase', paynow: 'purchase', billing: 'purchase', purchase: 'purchase',
    placeorder: 'purchase', orderconfirm: 'purchase', confirmorder: 'purchase', subscribe: 'purchase', delete: 'delete', deactivate: 'delete', unsubscribe: 'delete' };
  function urlRisk(url) {
    let path;
    try { path = decodeURIComponent(new URL(url, document.baseURI).pathname); } catch (e) { return null; }
    for (const segment of path.split('/')) {
      const parts = segment.replace(/([a-z])([A-Z])/g, '$1-$2').toLowerCase().split(/[-_.+ ]+/).filter(p => p && !/^(html?|php|aspx?|jsp|do)$/.test(p));
      if (parts.length > 3) continue;
      const joined = parts.join('');
      if (RISKY_WORDS[joined]) return RISKY_WORDS[joined];
      for (const p of parts) if (RISKY_WORDS[p]) return RISKY_WORDS[p];
      if (parts.includes('order') && (parts.includes('confirm') || parts.includes('place'))) return 'purchase';
    }
    return null;
  }
  // el.action can be shadowed by a field named "action".
  const actionOf = (form, submit) => (submit && submit.getAttribute('formaction')) || (form && form.getAttribute('action')) || '';
  const MONEY = /(?:[$€£¥₹₩₽]|\b(?:rs\.?|inr|usd|eur|gbp|idr|rp)\b)\s?\d|\d\s?(?:[$€£¥₹₩₽]|\b(?:rs|inr|usd|eur|gbp|kr)\b)/i;
  const TOTAL = /\b(total|subtotal|pay|payable|amount|cart|due|gesamt|importe|montant)\b|कुल|राशि|भुगतान|合計|合计|总计|합계|المجموع|الإجمالي/i;
  // A control without any name beside an amount to pay.
  function unlabelledPayment(t) {
    if (nameOf(t) || textOf(t)) return false;
    let n = t;
    for (let i = 0; i < 4 && (n = parentOf(n)); i++) {
      const around = textOf(n);
      if (around.length > 95) return false;
      if (MONEY.test(around) && TOTAL.test(around)) return true;
    }
    return false;
  }
  const submitOf = form => form && ([...form.elements].find(c => (c.type === 'submit' || c.type === 'image') && !c.disabled) || form.querySelector('input[type=image]'));
  // A press reaches every control around the touched node: the price inside "Pay", the button inside a link to the checkout.
  function risk(el) {
    for (let t = actionable(el); t; t = closest(parentOf(t), isInteractive)) {
      const r = riskOne(t);
      if (r) return { ...r, detail: stake(t, r) };
    }
    return null;
  }
  // "payNow" and "pay-now" as words. "post" and "reply" alone are how blogs number their entries.
  function identifierOf(t) {
    return [t.getAttribute('name'), t.id, t.getAttribute('data-testid'), t.getAttribute('data-action')].filter(Boolean)
      .map(s => s.replace(/([a-z])([A-Z])/g, '$1 $2').replace(/[-_.:]+/g, ' ').trim()).filter(s => !/^(post|reply)( ?\d+)?$/i.test(s)).join(' | ');
  }
  const wordCount = s => s.split(/\s+/).filter(Boolean).length;
  function riskOne(t) {
    // Pressing a text field only focuses it.
    if (roleOf(t) === 'textbox' || roleOf(t) === 'searchbox') return null;
    const name = nameOf(t) || textOf(t);
    // aria-label can say something other than what is drawn, so check every name the control has.
    const isLink = roleOf(t) === 'link';
    let said = [name, textOf(t), t.value && BUTTON_TYPES.has(t.type) ? t.value : '', t.title || '', hintOf(t)];
    // A long link label is a headline, not a command. Its address is still checked below.
    if (isLink) said = said.filter(s => wordCount(s) <= 6);
    else if (roleOf(t) === 'button') said.push(identifierOf(t));
    said = said.join(' | ');
    for (const [category, re] of RISK) if (re.test(said)) return { category, name: name || 'unlabelled button' };
    const link = closest(t, n => /^(a|area)$/i.test(n.tagName) && n.hasAttribute('href'));
    const byLink = link && urlRisk(link.getAttribute('href'));
    if (byLink) return { category: byLink, name: name || link.getAttribute('href') };
    const form = t.form || null;
    if (form && (t.type === 'submit' || t.type === 'image')) {
      if ([...form.elements].some(isSensitive)) return { category: 'account', name };
      const byForm = urlRisk(actionOf(form, t));
      if (byForm) return { category: byForm, name: name || 'unlabelled button' };
    }
    if (/^(button|link|)$/.test(roleOf(t)) && unlabelledPayment(t)) return { category: 'purchase', name: 'unlabelled button beside an amount' };
    return null;
  }
  function enterRisk(el) {
    const form = el.form || closest(el, n => tagOf(n) === 'form');
    if (tagOf(el) === 'button' || tagOf(el) === 'a' || BUTTON_TYPES.has(el.type)) return risk(el);
    if (tagOf(el) !== 'textarea' || !form) {
      const submit = submitOf(form);
      const r = submit && risk(submit);
      if (r) return r;
      if (form && [...form.elements].some(isSensitive)) return { category: 'account', name: nameOf(el) || 'form' };
      const byForm = form && urlRisk(actionOf(form));
      if (byForm) return { category: byForm, name: nameOf(el) || 'form' };
    }
    // Chat boxes send on Enter without a form.
    if ((editable(el) || tagOf(el) === 'textarea') && /\b(message|reply|comment|chat|post|tweet)\b/i.test(nameOf(el) + ' ' + (el.getAttribute('data-placeholder') || '')))
      return { category: 'send', name: nameOf(el), detail: clean('value' in el ? el.value : el.textContent, 300) };
    return null;
  }
  // The amount to pay beside a button, or the text it would send. The user sees it on the card, and the approval holds for it alone.
  function stake(el, r) {
    const t = actionable(el), form = t.form || closest(t, n => tagOf(n) === 'form');
    if (r.category === 'send') {
      const f = [...(form || document).querySelectorAll('textarea, [contenteditable=""], [contenteditable=true]')].filter(n => visible(n) && !isSensitive(n)).map(n => clean('value' in n ? n.value : n.textContent, 300)).filter(Boolean);
      return f.length === 1 ? f[0] : '';
    }
    if (r.category !== 'purchase') return '';
    for (let i = 0, n = t; i < 8 && (n = parentOf(n)) && tagOf(n) !== 'body'; i++) {
      const lines = (n.innerText || '').split('\n').map(l => l.trim()).filter(Boolean);
      const at = lines.findIndex(l => TOTAL.test(l) && !/subtotal/i.test(l) && (MONEY.test(l) || MONEY.test(lines[lines.indexOf(l) + 1] || '')));
      if (at >= 0) return clean(MONEY.test(lines[at]) ? lines[at] : lines[at] + ' ' + lines[at + 1], 80);
    }
    return '';
  }
  const token = r => r ? r.category + '|' + r.name + '|' + (r.detail || '') : null;
  // The approval is checked in the same turn as the click, so the page cannot
  // swap the target while the card is on screen.
  const unapproved = (r, approved) => r && token(r) !== approved ? { ok: false, needsApproval: true, category: r.category, name: r.name, detail: r.detail || '', token: token(r) } : null;

  // ---- Actions -----------------------------------------------------------
  function active() {
    let el = document.activeElement;
    for (let i = 0; el && i < 20; i++) {
      const doc = /^i?frame$/.test(tagOf(el)) && frameDoc(el);
      const inner = el.shadowRoot ? el.shadowRoot.activeElement : doc ? doc.activeElement : null;
      if (!inner) break;
      el = inner;
    }
    return el && el !== document.body && !(el.ownerDocument && el === el.ownerDocument.body && !editable(el)) ? el : null;
  }
  function resolve(target) {
    if (target && typeof target === 'object') {
      const hit = hitAt(target.x, target.y);
      return hit ? { el: hit } : { err: { ok: false, error: 'nothing at that point; coordinates must be inside the last screenshot' } };
    }
    const el = byRef(target);
    return el ? { el } : { err: STALE };
  }
  const info = el => ({ role: roleOf(el) || 'element', name: nameOf(el) || textOf(el), ...centre(el), sensitive: isSensitive(el), humanCheck: isHumanCheck(el) });

  // Moves the pointer onto an element, as the system does before a tap. Menus open on this.
  let under = null;
  function moveOnto(el, init, pointer) {
    if (under === el) return;
    const old = under && under.isConnected ? under : null;
    under = el;
    const fire = (n, type, related, bubbles) => {
      n.dispatchEvent(new PointerEvent('pointer' + type, { ...pointer, bubbles, relatedTarget: related }));
      n.dispatchEvent(new MouseEvent('mouse' + type, { ...init, bubbles, relatedTarget: related }));
    };
    const path = n => { const out = []; for (; n; n = parentOf(n)) out.push(n); return out; };
    if (old) { fire(old, 'out', el, true); path(old).filter(n => !contains(n, el)).forEach(n => fire(n, 'leave', el, false)); }
    fire(el, 'over', old, true);
    path(el).filter(n => !old || !contains(n, old)).reverse().forEach(n => fire(n, 'enter', old, false));
    fire(el, 'move', null, true);
  }

  // Galleries, sliders and some buttons for phones listen for touches alone. False when the page took the touch for itself.
  function touch(node, type, x, y) {
    try {
      const o = frameOffset(node), t = new Touch({ identifier: 1, target: node, clientX: x - o.x, clientY: y - o.y, pageX: x - o.x + scrollX, pageY: y - o.y + scrollY });
      const on = type === 'touchend' ? [] : [t];
      return node.dispatchEvent(new TouchEvent(type, { bubbles: true, cancelable: true, composed: true, touches: on, targetTouches: on, changedTouches: [t] }));
    } catch (e) { return true; /* no touch events here */ }
  }

  function press(el, x, y, hold) {
    const o = frameOffset(el);
    const init = { bubbles: true, cancelable: true, composed: true, clientX: x - o.x, clientY: y - o.y, view: el.ownerDocument.defaultView, button: 0 };
    const pointer = { ...init, pointerId: 1, pointerType: 'touch', isPrimary: true };
    moveOnto(el, init, pointer);
    el.dispatchEvent(new PointerEvent('pointerdown', { ...pointer, buttons: 1 }));
    // As a real tap does: the touch comes first, and a page that takes it gets no mouse events and no click.
    let taken = !touch(el, 'touchstart', x, y);
    const down = () => {
      const moves = el.dispatchEvent(new MouseEvent('mousedown', { ...init, buttons: 1 }));
      const f = moves && closest(el, n => typeof n.focus === 'function' && natively(n));
      if (f) { quietKeyboard(f); f.focus({ preventScroll: true }); }
      // A page that cancels the press keeps the focus where it put it: drawn menus close when their field loses it.
      else if (moves) { const a = active(); if (a) a.blur(); }
    };
    if (hold) down();
    const up = () => {
      el.dispatchEvent(new PointerEvent('pointerup', pointer));
      taken = !touch(el, 'touchend', x, y) || taken;
      if (!hold && !taken) down();
      if (hold || !taken) el.dispatchEvent(new MouseEvent('mouseup', init));
      return { ...init, taken };
    };
    return hold ? hold(init).then(up) : up();
  }
  const sleep = ms => new Promise(r => setTimeout(r, ms));
  // el.click() would report the place as (0, 0), and pages that draw or place things need the real one.
  const activate = (el, { taken, ...init }) => taken || el.dispatchEvent(new MouseEvent('click', { ...init, detail: 1 }));

  function click(target, kind, approved, seconds) {
    const { el, err } = resolve(target);
    if (err) return err;
    if (isHumanCheck(el)) return HUMAN;
    const point = typeof target === 'object';
    if (!point) {
      el.scrollIntoView({ block: 'center', inline: 'nearest', behavior: 'instant' });
      const cover = coveredBy(el);
      if (cover) return { ok: false, error: 'covered by ' + cover };
      if (el.matches(':disabled')) return { ok: false, error: label(el) + ' is disabled; something else has to be filled in or chosen first' };
    }
    const ask = unapproved(risk(el), approved);
    if (ask) return ask;
    const c = point ? target : centre(el);
    // A ref names the control; the events start at the node under the finger inside it.
    const hit = point ? el : hitAt(c.x, c.y);
    const node = hit && contains(el, hit) ? hit : el;
    const about = info(actionable(el));
    if (kind === 'long_press') {
      const ms = Math.min(Math.max((seconds || 0.7) * 1000, 500), 8000);
      return press(node, c.x, c.y, async init => {
        await sleep(500);
        node.dispatchEvent(new MouseEvent('contextmenu', { ...init, button: 2 }));
        // A little longer than asked, as a finger would: letting go at the exact moment can be too early.
        await sleep(ms - 250);
      }).then(() => ({ ok: true, ...about }));
    }
    let init = press(node, c.x, c.y);
    activate(node, init);
    if (kind === 'double_click') {
      init = press(node, c.x, c.y);
      activate(node, init);
      node.dispatchEvent(new MouseEvent('dblclick', init));
    }
    return { ok: true, ...about };
  }

  // Keeps the on-screen keyboard down while the agent has focus.
  function quietKeyboard(el) {
    if (!/^(input|textarea)$/.test(tagOf(el)) && !editable(el) || el.getAttribute('inputmode') === 'none') return;
    const old = el.getAttribute('inputmode');
    el.setAttribute('inputmode', 'none');
    const restore = () => { old === null ? el.removeAttribute('inputmode') : el.setAttribute('inputmode', old); };
    el.addEventListener('blur', restore, { once: true });
    // A tap by the user while the field is still focused should bring the keyboard back.
    el.addEventListener('touchstart', e => { if (e.isTrusted) { restore(); el.blur(); } }, { once: true, passive: true });
  }

  function setValue(el, v) {
    const win = el.ownerDocument.defaultView;
    const proto = tagOf(el) === 'textarea' ? win.HTMLTextAreaElement.prototype : win.HTMLInputElement.prototype;
    Object.getOwnPropertyDescriptor(proto, 'value').set.call(el, v);
  }
  const fire = (el, type, init) => el.dispatchEvent(new Event(type, { bubbles: true, composed: true, ...init }));
  const inputEvent = (el, data, inputType = 'insertText') => el.dispatchEvent(new InputEvent('input', { bubbles: true, composed: true, data, inputType }));
  const key = (el, type, k, extra) => el.dispatchEvent(new KeyboardEvent(type, { bubbles: true, cancelable: true, composed: true, key: k, ...extra }));

  function isCardNumber(text) {
    return (String(text).match(/\d(?:[ -]?\d){12,18}/g) || []).some(m => {
      const d = m.replace(/\D/g, '').split('').reverse().map(Number);
      return new Set(d).size > 1 && d.reduce((n, x, i) => n + (i % 2 ? (x * 2 > 9 ? x * 2 - 9 : x * 2) : x), 0) % 10 === 0;
    });
  }
  const WANTS = { date: 'YYYY-MM-DD', time: 'HH:MM', 'datetime-local': 'YYYY-MM-DDTHH:MM', month: 'YYYY-MM', week: 'YYYY-Www', number: 'a plain number', color: '#rrggbb' };
  function insert(el, text, clear) {
    if (isCardNumber(text)) return SECRET;
    quietKeyboard(el);
    el.focus({ preventScroll: true });
    if (editable(el)) {
      const doc = el.ownerDocument;
      if (clear) doc.execCommand('selectAll');
      else { const sel = doc.getSelection(); if (!sel.rangeCount || !contains(el, sel.anchorNode)) { sel.selectAllChildren(el); sel.collapseToEnd(); } }
      const before = el.textContent;
      if (!doc.execCommand('insertText', false, text) || (text && el.textContent === before)) {
        // Editors with their own model take a paste; writing into them breaks that model.
        try { const d = new DataTransfer(); d.setData('text/plain', text); el.dispatchEvent(new ClipboardEvent('paste', { bubbles: true, cancelable: true, composed: true, clipboardData: d })); } catch (e) { /* no paste here */ }
      }
      if (text && el.textContent === before) {
        el.textContent = clear ? text : before + text;
        inputEvent(el, text);
      }
      return { ok: true, value: clean(el.textContent) };
    }
    if (el.readOnly || el.disabled) return { ok: false, error: label(el) + ' is read-only or disabled' };
    if (clear && el.value) { setValue(el, ''); inputEvent(el, null, 'deleteContentBackward'); }
    const chars = Array.from(text);
    const typed = /^(date|time|datetime-local|month|week|range|color|number)$/.test(el.type);
    if (typed || chars.length > 120) { setValue(el, (typed ? '' : el.value) + text); inputEvent(el, text); }
    else for (const ch of chars) {
      key(el, 'keydown', ch); key(el, 'keypress', ch);
      setValue(el, el.value + ch);
      inputEvent(el, ch);
      key(el, 'keyup', ch);
    }
    fire(el, 'change');
    if (text && !el.value && WANTS[el.type]) return { ok: false, error: label(el) + ' did not take ' + quote(clean(text, 40)) + '; it wants ' + WANTS[el.type] };
    return { ok: true, value: clean(el.value) };
  }

  function typeText(text) {
    const el = active();
    if (!el) return { ok: false, error: 'no field is focused; click the field first' };
    if (isSensitive(el)) return SECRET;
    if (isHumanCheck(el)) return HUMAN;
    if (roleOf(el) !== 'textbox' && roleOf(el) !== 'searchbox' && roleOf(el) !== 'combobox' && roleOf(el) !== 'spinbutton' || tagOf(el) === 'select' || (!editable(el) && !('value' in el)))
      return { ok: false, error: label(el) + ' does not accept text; click a text field first' };
    return { name: nameOf(el), ...insert(el, String(text), false) };
  }

  function formInput(ref, value, approved) {
    let el = byRef(ref);
    if (!el) return STALE;
    if (tagOf(el) === 'label' && el.control) el = el.control;
    if (isSensitive(el)) return SECRET;
    if (isHumanCheck(el)) return HUMAN;
    el.scrollIntoView({ block: 'center', inline: 'nearest', behavior: 'instant' });
    const name = nameOf(el), role = roleOf(el);
    if (tagOf(el) === 'select') {
      const want = String(value).trim().toLowerCase();
      const opts = [...el.options];
      const opt = opts.find(o => clean(o.text).toLowerCase() === want) || opts.find(o => o.value.toLowerCase() === want);
      if (!opt) return { ok: false, error: 'no option ' + quote(String(value)) + '; options are ' + opts.slice(0, 30).map(o => quote(clean(o.text))).join(', ') };
      opt.selected = true;
      fire(el, 'input'); fire(el, 'change');
      return { ok: true, name, value: clean(opt.text) };
    }
    if (['checkbox', 'radio', 'switch', 'menuitemcheckbox', 'menuitemradio'].includes(role)) {
      const want = value === true || /^(true|on|yes|checked)$/i.test(String(value));
      const isOn = () => 'checked' in el ? el.checked : el.getAttribute('aria-checked') === 'true';
      if (isOn() !== want) {
        const ask = unapproved(risk(el), approved);
        if (ask) return ask;
        el.click();
      }
      return { ok: true, name, value: isOn() ? 'checked' : 'unchecked' };
    }
    if (tagOf(el) === 'input' && !BUTTON_TYPES.has(el.type) || tagOf(el) === 'textarea' || editable(el)) return { name, ...insert(el, String(value), true) };
    return { ok: false, error: label(el) + ' is not a form field' };
  }

  // The number comes from the app after the user allowed it, so it goes only into a field that asks for one.
  function fillPhone(ref, number) {
    const el = byRef(ref);
    if (!el) return STALE;
    if (isSensitive(el)) return SECRET;
    if (isHumanCheck(el)) return HUMAN;
    const says = [nameOf(el), el.name, el.id, el.getAttribute('autocomplete'), el.placeholder, nameOf(el) ? '' : labelBefore(el)].join(' ');
    if (tagOf(el) !== 'input' || !/^(tel|text|number)$/.test(el.type) || !(el.type === 'tel' || /phone|mobile|whats ?app|\btel\b|contact n|मोबाइल|फ़ोन|फोन/i.test(says)))
      return { ok: false, error: label(el) + ' does not look like a phone number field' };
    // Without a number this only says whether the field fits.
    if (!number) return { ok: true, name: nameOf(el) };
    if (el.maxLength > 0 && el.maxLength < number.length) return { ok: false, error: 'the saved number has ' + number.length + ' digits and this field takes ' + el.maxLength + '; ask the user to type it' };
    el.scrollIntoView({ block: 'center', inline: 'nearest', behavior: 'instant' });
    const r = insert(el, number, true);
    return r.ok ? { ok: true, name: nameOf(el) } : r;
  }

  // The boxes of a code: often one for each digit.
  function codeBoxes(el) {
    if (el.maxLength !== 1) return [el];
    for (let i = 0, n = el; i < 5 && (n = parentOf(n)); i++) {
      const all = [...n.querySelectorAll('input')].filter(b => b.maxLength === 1 && visible(b));
      if (all.length >= 4) return all;
    }
    return [el];
  }
  // The user fills this field. iOS offers the code from the message above the keyboard when the field says what it is for.
  function codeReady(ref) {
    const el = byRef(ref);
    if (!el) return STALE;
    if (isHumanCheck(el)) return HUMAN;
    if (tagOf(el) !== 'input' || BUTTON_TYPES.has(el.type) || /^(checkbox|radio|hidden)$/.test(el.type) || el.type === 'password' && !/otp|code|one.?time|pin/i.test([nameOf(el), el.name, el.id].join(' ')))
      return { ok: false, error: label(el) + ' is not a code field' };
    for (const b of codeBoxes(el)) if (!/one-time-code/.test(b.getAttribute('autocomplete') || '')) b.setAttribute('autocomplete', 'one-time-code');
    const a = active();
    if (a) a.blur();
    el.scrollIntoView({ block: 'center', inline: 'nearest', behavior: 'instant' });
    return { ok: true, name: nameOf(el) };
  }
  // Says only whether the code is in, never what it is.
  function codeState(ref) {
    const el = byRef(ref);
    if (!el || !visible(el)) return { ok: true, gone: true };
    const boxes = codeBoxes(el), size = boxes.reduce((n, b) => n + b.value.trim().length, 0);
    const need = boxes.length > 1 ? boxes.length : el.maxLength >= 4 && el.maxLength <= 8 ? el.maxLength : 4;
    return { ok: true, gone: false, filled: size >= need, size };
  }

  // The words of the small area around an element: "Slide to pay" stands beside the handle, not on it.
  function near(el) {
    let said = '';
    for (let n = el, i = 0; n && i < 5 && tagOf(n) !== 'body'; n = parentOf(n), i++) {
      const s = [nameOf(n), textOf(n)].join(' ').trim();
      if (s.length > 160) break;
      said = s || said;
    }
    return said;
  }
  // A drag can pay, delete or pass a human check, so both ends and the words around them count.
  function dragRisk(a, b) {
    for (const el of [a, b]) {
      const r = risk(el);
      if (r) return r;
      const said = near(el);
      for (const [category, re] of RISK) if (re.test(said)) return { category, name: clean(said, 60) };
    }
    return null;
  }
  const slideCheck = el => /captcha|\b(human|robot|puzzle)\b|(slide|drag|swipe)[^.]{0,20}\b(verify|unlock)\b/i.test(near(el));
  function ends(from, to) {
    const a = resolve(from), b = resolve(to);
    if (a.err || b.err) return { err: a.err || b.err };
    if ([a.el, b.el].some(el => isHumanCheck(el) || slideCheck(el))) return { err: HUMAN };
    return { a: a.el, b: b.el };
  }
  async function drag(from, to, approved) {
    const { a, b, err } = ends(from, to);
    if (err) return err;
    const ask = unapproved(dragRisk(a, b), approved);
    if (ask) return ask;
    if (typeof from !== 'object') a.scrollIntoView({ block: 'nearest', inline: 'nearest', behavior: 'instant' });
    const place = () => [typeof from === 'object' ? from : centre(a), typeof to === 'object' ? to : centre(b)];
    let [p, q] = place();
    const v = window.visualViewport;
    if (q.x < 0 || q.y < 0 || q.x > v.width || q.y > v.height) return { ok: false, error: 'both ends must be on screen; scroll so that both show' };
    const node = hitAt(p.x, p.y) || a, about = info(actionable(a));
    const at = (el, x, y) => { const o = frameOffset(el); return { bubbles: true, cancelable: true, composed: true, clientX: x - o.x, clientY: y - o.y, view: el.ownerDocument.defaultView, button: 0, buttons: 1 }; };
    const finger = { pointerId: 1, pointerType: 'touch', isPrimary: true };
    const source = closest(node, n => n.draggable === true);
    const data = source ? new DataTransfer() : null;
    const dnd = (el, type, x, y) => el.dispatchEvent(new DragEvent(type, { ...at(el, x, y), dataTransfer: data }));
    moveOnto(node, at(node, p.x, p.y), { ...at(node, p.x, p.y), ...finger });
    // An open hover menu closes now, and what was below it moves up.
    [p, q] = place();
    node.dispatchEvent(new PointerEvent('pointerdown', { ...at(node, p.x, p.y), ...finger }));
    node.dispatchEvent(new MouseEvent('mousedown', at(node, p.x, p.y)));
    const carried = source && dnd(source, 'dragstart', p.x, p.y);
    const before = mutations;
    if (!carried) touch(node, 'touchstart', p.x, p.y);
    let over = node;
    for (let i = 1; i <= 12; i++) {
      await sleep(20);
      const x = p.x + (q.x - p.x) * i / 12, y = p.y + (q.y - p.y) * i / 12;
      const hit = hitAt(x, y) || over;
      if (carried) {
        if (hit !== over) { dnd(hit, 'dragenter', x, y); dnd(over, 'dragleave', x, y); }
        dnd(hit, 'dragover', x, y);
      } else {
        // A touch pointer stays with the element where it went down.
        (node.isConnected ? node : hit).dispatchEvent(new PointerEvent('pointermove', { ...at(node, x, y), ...finger }));
        hit.dispatchEvent(new MouseEvent('mousemove', at(hit, x, y)));
        touch(node, 'touchmove', x, y);
      }
      over = hit;
    }
    if (carried) { dnd(over, 'drop', q.x, q.y); dnd(source, 'dragend', q.x, q.y); }
    else {
      (node.isConnected ? node : over).dispatchEvent(new PointerEvent('pointerup', { ...at(node, q.x, q.y), ...finger, buttons: 0 }));
      over.dispatchEvent(new MouseEvent('mouseup', { ...at(over, q.x, q.y), buttons: 0 }));
      touch(node, 'touchend', q.x, q.y);
      await sleep(50);
      // A finger also moves a strip that scrolls by itself, which made-up events do not. The page as a whole has its own action.
      const strip = mutations === before && closest(node, n => n !== document.body && n !== document.documentElement &&
        (n.scrollWidth > n.clientWidth + 4 && Math.abs(q.x - p.x) > Math.abs(q.y - p.y) || n.scrollHeight > n.clientHeight + 4 && Math.abs(q.y - p.y) >= Math.abs(q.x - p.x)) &&
        /auto|scroll/.test(styleOf(n).overflowX + styleOf(n).overflowY));
      if (strip) {
        const x0 = strip.scrollLeft, y0 = strip.scrollTop;
        strip.scrollBy({ left: p.x - q.x, top: p.y - q.y, behavior: 'smooth' });
        await sleep(500);
        if (strip.scrollLeft !== x0 || strip.scrollTop !== y0) about.scrolled = 'the strip scrolled to ' + Math.round(strip.scrollLeft) + ' of ' + (strip.scrollWidth - strip.clientWidth);
      }
    }
    under = over;
    return { ok: true, ...about, to: nameOf(actionable(b)) || textOf(actionable(b)).slice(0, 60) };
  }

  const MODIFIERS = { Control: 'ctrlKey', Shift: 'shiftKey', Alt: 'altKey', Meta: 'metaKey' };
  // "Control+Shift+K": the page's own shortcuts. Text is never entered this way.
  async function pressCombo(k, approved) {
    const held = k.split('+'), last = held.pop();
    const special = last in KEYCODES;
    if (!last || !held.every(m => m in MODIFIERS) || !special && !/^[a-z0-9]$/i.test(last)) return { ok: false, error: 'write a combination as Control+Shift+K, with Control, Shift, Alt or Meta before one letter, digit or named key' };
    const el = active() || document.body;
    if (isHumanCheck(el)) return HUMAN;
    if (isSensitive(el)) return SECRET;
    const ask = last === 'Enter' && unapproved(enterRisk(el), approved);
    if (ask) return ask;
    const on = {};
    for (const m of held) { on[MODIFIERS[m]] = true; key(el, 'keydown', m, { code: m + 'Left', ...on }); await sleep(30); }
    const name = special ? last : on.shiftKey ? last.toUpperCase() : last.toLowerCase();
    const code = special ? last : (/\d/.test(last) ? 'Digit' : 'Key') + last.toUpperCase();
    const extra = { code, keyCode: special ? KEYCODES[last] : last.toUpperCase().charCodeAt(0), ...on };
    key(el, 'keydown', name, extra);
    await sleep(60);
    key(el, 'keyup', name, extra);
    for (const m of held.reverse()) { on[MODIFIERS[m]] = false; key(el, 'keyup', m, { code: m + 'Left', ...on }); }
    return { ok: true };
  }

  const KEYCODES = { Enter: 13, Escape: 27, Tab: 9, Backspace: 8, ArrowUp: 38, ArrowDown: 40, ArrowLeft: 37, ArrowRight: 39 };
  async function pressKey(k, approved) {
    if (k.includes('+')) return pressCombo(k, approved);
    if (!(k in KEYCODES)) return { ok: false, error: 'unknown key ' + k + '; use one of ' + Object.keys(KEYCODES).join(', ') };
    const el = active() || document.body;
    if (isHumanCheck(el)) return HUMAN;
    if (k === 'Backspace' && isSensitive(el)) return SECRET;
    if (k === 'Enter') { const ask = unapproved(enterRisk(el), approved); if (ask) return ask; }
    const startUrl = location.href, startMutations = mutations;
    const extra = { code: k, keyCode: KEYCODES[k], which: KEYCODES[k] };
    const proceed = key(el, 'keydown', k, extra) && (k !== 'Enter' || key(el, 'keypress', k, extra));
    key(el, 'keyup', k, extra);
    if (!proceed) return { ok: true };
    const tag = tagOf(el);
    if (k === 'Tab') {
      const stops = [...document.querySelectorAll('a[href], button, input, select, textarea, [tabindex], [contenteditable]')].filter(e => e.tabIndex >= 0 && !e.disabled && visible(e));
      const next = stops[stops.indexOf(el) + 1];
      if (next) { quietKeyboard(next); next.focus(); return { ok: true, name: nameOf(next) }; }
    } else if (k === 'Backspace') {
      if (editable(el)) el.ownerDocument.execCommand('delete');
      else if (roleOf(el) === 'textbox' && el.value) { setValue(el, Array.from(el.value).slice(0, -1).join('')); inputEvent(el, null, 'deleteContentBackward'); }
    } else if (k === 'Enter') {
      if (tag === 'textarea') { setValue(el, el.value + '\n'); inputEvent(el, null, 'insertLineBreak'); }
      else if (editable(el)) el.ownerDocument.execCommand('insertParagraph');
      else if (tag === 'button' || tag === 'a' || tag === 'summary' || BUTTON_TYPES.has(el.type)) el.click();
      else if (el.form) {
        await new Promise(r => setTimeout(r, 300));
        if (location.href === startUrl && mutations === startMutations && el.isConnected && el.form) {
          const ask = unapproved(enterRisk(el), approved);
          if (ask) return ask;
          const submit = submitOf(el.form);
          submit ? el.form.requestSubmit(submit.type === 'submit' ? submit : undefined) : el.form.requestSubmit();
        }
      }
    }
    return { ok: true };
  }

  // One screen at a time: a long jump skips the markers that make lists load more.
  async function scroll(target, direction, amount) {
    let start = null;
    if (target) { const r = resolve(target); if (r.err) return r.err; start = r.el; }
    const horizontal = direction === 'left' || direction === 'right';
    const page = document.scrollingElement;
    const box = start && closest(start, n => {
      if (n === page || tagOf(n) === 'body') return false;
      const s = styleOf(n);
      return horizontal ? /auto|scroll/.test(s.overflowX) && n.scrollWidth > n.clientWidth : /auto|scroll/.test(s.overflowY) && n.scrollHeight > n.clientHeight;
    }) || page;
    const size = box === page ? (horizontal ? innerWidth : innerHeight) : (horizontal ? box.clientWidth : box.clientHeight);
    const at = () => horizontal ? box.scrollLeft : box.scrollTop;
    const extent = () => horizontal ? box.scrollWidth : box.scrollHeight;
    const pause = ms => new Promise(r => setTimeout(r, ms));
    const back = direction === 'up' || direction === 'left';
    const before = at(), extentBefore = extent(), end = performance.now() + 7000;
    for (let left = (amount || 0.8) * size; left > 1 && performance.now() < end;) {
      const from = at(), step = Math.min(left, 0.8 * size);
      box.scrollBy({ [horizontal ? 'left' : 'top']: back ? -step : step, behavior: 'instant' });
      const moved = Math.abs(at() - from);
      left -= Math.max(moved, 0);
      if (left > 1 || moved < step - 1) await pause(60);
      if (moved < step - 1) {
        if (back) break;
        // At the end: give a list that loads on demand a moment to grow.
        const was = extent();
        for (let i = 0; i < 12 && extent() <= was; i++) await pause(100);
        if (extent() <= was) break;
      }
    }
    return { ok: true, moved: Math.round(at() - before), position: Math.round(at()), max: Math.max(0, Math.round(extent() - size)), grew: Math.max(0, Math.round(extent() - extentBefore)) };
  }

  function drawnText(root) {
    let out = '';
    (function walk(n) {
      if (out.length > 400000) return;
      for (const c of drawn(n)) {
        if (c.nodeType === 3) { out += c.nodeValue.replace(/\s+/g, ' '); continue; }
        if (c.nodeType !== 1 || c.id === OVERLAY_ID || /^(script|style|noscript|template|select|textarea)$/.test(tagOf(c))) continue;
        const s = styleOf(c);
        if (s.display === 'none' || s.visibility === 'hidden' || parseFloat(s.opacity) === 0) continue;
        const doc = /^i?frame$/.test(tagOf(c)) && frameDoc(c);
        const block = tagOf(c) === 'br' || !/^(inline|contents)/.test(s.display);
        if (block) out += '\n';
        if (doc && doc.body) walk(doc.body); else walk(c);
        if (block) out += '\n';
      }
    })(root);
    return out;
  }
  // Only the lines around the asked words: a label often stands on the line before its value.
  function passages(text, words) {
    const lines = text.split('\n'), keep = new Set(), absent = [], more = [];
    for (const w of words) {
      let n = 0;
      for (let i = 0; i < lines.length; i++) {
        if (!lines[i].toLowerCase().includes(w.toLowerCase())) continue;
        if (++n > 6) continue;
        for (let k = Math.max(0, i - 1); k <= Math.min(lines.length - 1, i + 2); k++) keep.add(k);
      }
      if (!n) absent.push(quote(w));
      if (n > 6) more.push(quote(w) + ' is on ' + n + ' lines');
    }
    let out = '', last = -1;
    for (const i of [...keep].sort((a, b) => a - b)) { out += (i > last + 1 ? '...\n' : '') + clean(lines[i], 300) + '\n'; last = i; }
    if (more.length) out += '(only the first 6 places are shown: ' + more.join(', ') + '. To count or add up, read the page without look_for)\n';
    if (absent.length) out += '(not in the text shown on the page: ' + absent.join(', ') + '. It may use other words, or keep them in a part that opens on a press.)';
    return out.trim();
  }

  // The lines the model was given at its last reading, for a reading of only what a list has gained.
  let lastRead = [];
  // The positions of the lines that are new. Two entries of a list can look the same, so lines are compared in order and never by their text alone:
  // an entry that is left out without a word makes a count or a sum wrong.
  function newLines(lines) {
    const all = (a, b) => Array.from({ length: Math.max(0, b - a) }, (_, k) => a + k);
    let a = 0, x = lastRead.length, y = lines.length;
    while (a < x && a < y && lastRead[a] === lines[a]) a++;
    while (x > a && y > a && lastRead[x - 1] === lines[y - 1]) { x--; y--; }
    const old = lastRead.slice(a, x), now = lines.slice(a, y);
    if (!old.length) return all(a, y);
    // A list that drops what has left the screen: the end of the last reading is the start of this one.
    for (let k = Math.min(old.length, now.length); k > 2; k--) {
      let same = 0;
      while (same < k && old[old.length - k + same] === now[same]) same++;
      if (same === k) return all(a + k, y);
    }
    if (old.length * now.length > 9e6) return all(a, y);
    // Changes in several places: the longest common sequence of lines is what was there before.
    const w = now.length + 1, t = new Uint16Array((old.length + 1) * w);
    for (let i = old.length - 1; i >= 0; i--) for (let j = now.length - 1; j >= 0; j--)
      t[i * w + j] = old[i] === now[j] ? t[(i + 1) * w + j + 1] + 1 : Math.max(t[(i + 1) * w + j], t[i * w + j + 1]);
    const fresh = new Set();
    for (let i = 0, j = 0; j < now.length;) {
      if (i < old.length && old[i] === now[j]) { i++; j++; }
      else if (i < old.length && t[(i + 1) * w + j] >= t[i * w + j + 1]) i++;
      else fresh.add(a + j++);
    }
    // A price or a time that repeats says nothing alone, so a new line brings the few short ones after it.
    let run = 0;
    for (let k = a; k < y; k++) {
      if (fresh.has(k)) run = 4;
      else if (run > 0 && lines[k].length <= 30) { fresh.add(k); run--; }
      else run = 0;
    }
    return [...fresh].sort((p, q) => p - q);
  }

  function pageText(maxChars = 12000, lookFor = [], onlyNew = false) {
    const body = document.body;
    if (!body) return { ok: true, title: document.title, url: location.href, text: '' };
    const squash = s => (s || '').replace(/[ \t\u00a0]+/g, ' ').replace(/\s*\n\s*/g, '\n').trim();
    // innerText leaves out what web components and frames draw themselves.
    const deep = [...body.querySelectorAll('*')].some(n => n.shadowRoot) || (document.querySelector('iframe') && squash(body.innerText).length < 200);
    const inner = n => !n ? '' : deep ? drawnText(n) : n.innerText;
    let text = squash(inner(document.querySelector('main, [role=main]') || document.querySelector('article')));
    // The marked part can be a banner or one card of a list while the content is elsewhere.
    const whole = squash(inner(body));
    if (text.length < 40 || text.length < whole.length / 4) text = whole;
    const words = lookFor.map(w => clean(w)).filter(Boolean);
    if (words.length) text = passages(whole, words);
    if (words.length) return { ok: true, title: document.title, url: location.href, text: text.length > maxChars ? text.slice(0, maxChars) + '\n(cut at ' + maxChars + ' of ' + text.length + ' characters)' : text };
    const lines = text.split('\n'), fresh = onlyNew && lastRead.length ? newLines(lines) : null;
    const show = fresh || lines.map((_, k) => k), total = show.reduce((n, k) => n + lines[k].length + 1, -1);
    let out = show.map(k => lines[k]).join('\n'), end = lines.length;
    if (total > maxChars) {
      out = out.slice(0, maxChars);
      // What is behind the cut was not given, and the next reading of what is new starts there.
      end = show[out.split('\n').length - 1];
      out += '\n(cut at ' + maxChars + ' of ' + total + ' characters; only_new returns the rest)';
    }
    if (fresh) {
      const left = lines.length - fresh.length;
      out = fresh.length ? out + (left ? '\n(' + left + ' lines left out: you have read them)' : '') : '(nothing new since your last reading)';
    }
    lastRead = lines.slice(0, end);
    text = out;
    return { ok: true, title: document.title, url: location.href, text };
  }

  // Choices, and links that only load another page: the rules and the check of every navigation cover these, so no second opinion is asked.
  function plainPress(t) {
    const role = roleOf(t);
    if (/^(checkbox|radio|option|tab|combobox)$/.test(role)) return !/(^|[/._-])(account|settings?|privacy|security|preferences|profile)([/._-]|$)/i.test(location.pathname);
    if (tagOf(t) !== 'a' || role !== 'link' || t.hasAttribute('onclick') || textOf(t).length < 3) return false;
    try { const u = new URL(t.getAttribute('href'), location.href); return /^https?:$/.test(u.protocol) && u.origin + u.pathname + u.search !== location.origin + location.pathname + location.search; }
    catch (e) { return false; }
  }

  // What a second opinion on a press needs to know: the control and its surroundings. `key` names the control for a cache.
  function pressContext(target) {
    const { el, err } = resolve(target);
    if (err) return err;
    const t = actionable(el), role = roleOf(t);
    if (role === 'textbox' || role === 'searchbox') return { ok: true, key: '', text: '' };
    const own = nameOf(t) || textOf(t);
    let around = '', n = t;
    for (let i = 0; i < 6 && (n = parentOf(n)); i++) {
      if (tagOf(n) === 'body') { if (!around && textOf(n).length <= 95) around = textOf(n); break; }
      const s = textOf(n);
      if (s) around = s;
      if (around.length > own.length + 40) break;
    }
    const form = t.form || closest(t, x => tagOf(x) === 'form');
    const link = closest(t, x => tagOf(x) === 'a' && x.hasAttribute('href'));
    const fields = form ? [...form.elements] : n && n.querySelectorAll ? [...n.querySelectorAll('input, textarea, select')] : [];
    const said = [
      ['control', (role || 'element') + ' ' + quote(own)],
      ['attributes', ['type', 'name', 'id', 'class', 'title', 'data-testid'].map(a => t.getAttribute(a) && a + '=' + clean(t.getAttribute(a), 60)).filter(Boolean).join(' ')],
      ['link', link ? clean(link.getAttribute('href'), 200) : ''],
      ['form', form ? (form.getAttribute('method') || 'get') + ' ' + clean(actionOf(form, t), 200) : ''],
      ['fields', fields.filter(f => !BUTTON_TYPES.has(f.type) && f.type !== 'hidden' && tagOf(f) !== 'button').slice(0, 8).map(f => nameOf(f) || f.name || f.type).join(', ')],
      ['nearby text', clean(around, 300)],
    ].filter(p => p[1]).map(p => p[0] + ': ' + p[1]).join('\n');
    return { ok: true, plain: plainPress(t), key: said, text: said };
  }

  // Codes and card numbers that the user has typed stay out of pictures.
  let veiled = [];
  function veil(on) {
    for (const [el, old, how] of veiled) old ? el.style.setProperty('-webkit-text-security', old, how) : el.style.removeProperty('-webkit-text-security');
    veiled = [];
    if (on) for (const doc of [document, ...[...document.querySelectorAll('iframe')].map(frameDoc).filter(Boolean)]) for (const el of doc.querySelectorAll('input, textarea')) {
      if (!el.value || el.type === 'password' || !isSensitive(el)) continue;
      veiled.push([el, el.style.getPropertyValue('-webkit-text-security'), el.style.getPropertyPriority('-webkit-text-security')]);
      el.style.setProperty('-webkit-text-security', 'disc', 'important');
      wasPassword.add(el);
    }
    return { ok: true, count: veiled.length };
  }
  const secrets = () => ({ ok: true, found: [...document.querySelectorAll('input, textarea')].some(el => visible(el) && isSensitive(el)) });

  // Enough of the page to say what kind it is.
  function brief() {
    const text = ((document.body || {}).innerText || '').replace(/\s+/g, ' ').trim();
    const secret = document.querySelector('input[type=password]') ? 'has a password field\n' : '';
    return { ok: true, text: 'title: ' + document.title + '\n' + secret + (text.length > 5600 ? text.slice(0, 4400) + ' … ' + text.slice(-1100) : text), chars: text.length };
  }

  function clearHighlight() {
    const o = document.getElementById(OVERLAY_ID);
    if (o) o.remove();
    return { ok: true };
  }
  function highlight(target, ms) {
    clearHighlight();
    const { el, err } = resolve(target);
    if (err) return err;
    if (typeof target !== 'object') el.scrollIntoView({ block: 'center', inline: 'nearest', behavior: 'instant' });
    const r = typeof target === 'object' ? { x: target.x - 14, y: target.y - 14, w: 28, h: 28 } : rect(el);
    const o = document.createElement('div');
    o.id = OVERLAY_ID;
    o.setAttribute('aria-hidden', 'true');
    o.style.cssText = 'position:fixed;pointer-events:none;z-index:2147483647;border:3px solid #d97757;border-radius:8px;box-sizing:border-box;' +
      'left:' + (r.x - 4) + 'px;top:' + (r.y - 4) + 'px;width:' + (r.w + 8) + 'px;height:' + (r.h + 8) + 'px';
    document.documentElement.appendChild(o);
    setTimeout(() => o.remove(), ms || 300);
    return { ok: true };
  }

  // What every control said before the first action of a reply. A later press in that reply relies on it.
  let said = new Map();
  function remember() {
    said = new Map();
    for (const [r, w] of refs) { const el = w.deref(); if (el && el.isConnected) said.set(r, roleOf(el) + plainName(el)); }
    return { ok: true };
  }
  function sameControl(ref) {
    const el = byRef(ref);
    return { ok: !!el && said.get(ref) === roleOf(el) + plainName(el) };
  }

  Object.assign(NS, {
    remember: json(remember),
    sameControl: json(sameControl),
    readPage: json(readPage),
    changes: json(changes),
    click: json(click),
    drag: json(drag),
    riskOfDrag: json((from, to) => { const { a, b, err } = ends(from, to); if (err) return err; const r = dragRisk(a, b); return { ok: true, category: r ? r.category : null, name: r ? r.name : nameOf(actionable(a)), token: token(r) }; }),
    typeText: json(typeText),
    formInput: json(formInput),
    pressKey: json(pressKey),
    scroll: json(scroll),
    scrollTo: json(ref => { const el = byRef(ref); if (!el) return STALE; el.scrollIntoView({ block: 'center', inline: 'nearest', behavior: 'instant' }); return { ok: true, ...info(el) }; }),
    pageText: json(pageText),
    fillPhone: json(fillPhone),
    codeReady: json(codeReady),
    codeState: json(codeState),
    rectOf: json(ref => { const el = byRef(ref); return el ? { ok: true, ...rect(el) } : STALE; }),
    describe: json(ref => { const el = byRef(ref); return el ? { ok: true, ...info(el) } : STALE; }),
    describeActive: json(() => { const el = active(); return el ? { ok: true, ...info(el) } : { ok: false, error: 'no field is focused; click the field first' }; }),
    riskOf: json(target => { const { el, err } = resolve(target); if (err) return err; const r = risk(el); return { ok: true, category: r ? r.category : null, name: r ? r.name : nameOf(actionable(el)), detail: r ? r.detail || '' : '', token: token(r) }; }),
    pressContext: json(pressContext),
    brief: json(brief),
    formErrors: json(formErrors),
    veil: json(veil),
    secrets: json(secrets),
    urlRisk: json(url => ({ ok: true, category: urlRisk(url) })),
    riskOfEnter: json(() => { const el = active(); const r = el && enterRisk(el); return { ok: true, category: r ? r.category : null, name: r ? r.name : '', detail: r ? r.detail || '' : '', token: token(r || null) }; }),
    // Nothing came for this long, and nothing on the screen says that something is still loading.
    idleMs: json(() => {
      const signs = '[aria-busy="true"],[role="progressbar"],progress,[class*="spinner" i],[class*="loader" i],[class*="loading" i],[class*="skeleton" i],[class*="shimmer" i]';
      const text = ((document.body || {}).innerText || '').trim();
      const busy = text.length < 200 || /\b(loading|please wait|searching|fetching)\b/i.test(text.slice(0, 3000)) || Array.from(document.querySelectorAll(signs)).slice(0, 200).some(visible);
      return { ok: true, ms: busy ? 0 : performance.now() - Math.max(lastMutation, lastLoad) };
    }),
    // `chars` also counts text that is not drawn: only its changes matter.
    quietMs: json(() => ({ ok: true, ms: performance.now() - lastMutation, doc: docToken, web: /^http/.test(location.href), ready: document.readyState !== 'loading',
      chars: document.body ? document.body.textContent.length : 0 })),
    state: json(() => ({ ok: true, href: location.href, mutations, doc: docToken })),
    viewport: json(() => { const v = window.visualViewport; return { ok: true, width: v.width, height: v.height, x: v.offsetLeft, y: v.offsetTop }; }),
    highlight: json(highlight),
    clearHighlight: json(clearHighlight)
  });
  window.__Saarthi = NS;
})();
