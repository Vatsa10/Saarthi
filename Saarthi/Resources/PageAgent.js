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
      for (const c of (n.shadowRoot || n).childNodes) {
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
    if (['iframe', 'form', 'ul', 'ol', 'li', 'nav', 'main', 'header', 'footer', 'section'].includes(tag) || LANDMARK_ROLES.has(roleOf(el))) return '';
    return textOf(el);
  }

  function isSensitive(el) {
    if (!el || el.nodeType !== 1) return false;
    if (tagOf(el) === 'input') {
      if (el.type === 'password') { wasPassword.add(el); return true; }
      if (el.type !== 'hidden' && (BUTTON_TYPES.has(el.type) || el.type === 'checkbox' || el.type === 'radio')) return false;
    } else if (!['textarea', 'select'].includes(tagOf(el)) && !editable(el)) return false;
    if (wasPassword.has(el)) return true;
    const ac = (el.getAttribute('autocomplete') || '').toLowerCase().split(/\s+/);
    if (ac.some(a => /^(cc-.*|one-time-code|current-password|new-password)$/.test(a))) return true;
    if (/pass(word|wd)|cvv|cvc|card.?num|otp|one.?time/i.test((el.getAttribute('name') || '') + ' ' + el.id)) return true;
    return /\b(password|passcode|otp|cvv|cvc|card number|one[- ]time|(verification|security) code)\b/i.test(nameOf(el));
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
    if (!r) { r = 'ref_' + nextRef++; refOf.set(el, r); refs.set(r, new WeakRef(el)); }
    return r;
  }
  function byRef(ref) {
    const w = refs.get(String(ref));
    const el = w && w.deref();
    return el && el.isConnected ? el : null;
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

  // ---- Tree --------------------------------------------------------------
  function describeLine(el, role, interactive) {
    const name = nameOf(el);
    let line = role || 'clickable';
    if (name) line += ' ' + quote(name);
    if (role === 'heading') line += ' level=' + (el.getAttribute('aria-level') || tagOf(el).slice(1));
    if (interactive || role === 'iframe') line += ' [' + refFor(el) + ']';
    if (role === 'link' && el.getAttribute('href')) line += ' href=' + quote(clean(el.getAttribute('href'), 200));
    if (isHumanCheck(el)) line += ' human-check';
    if (role === 'textbox' || role === 'searchbox' || role === 'combobox' || role === 'slider' || role === 'spinbutton') {
      const raw = tagOf(el) === 'select' ? (el.selectedOptions[0] || {}).text : 'value' in el ? el.value : editable(el) ? el.textContent : '';
      if (isSensitive(el)) line += ' sensitive filled=' + (raw ? 'yes' : 'no');
      else if (raw) line += ' value=' + quote(clean(raw));
    }
    if (el.checked === true || el.getAttribute('aria-checked') === 'true') line += ' checked';
    if (el.getAttribute('aria-selected') === 'true') line += ' selected';
    if (el.getAttribute('aria-expanded')) line += ' expanded=' + el.getAttribute('aria-expanded');
    if (el.disabled || el.getAttribute('aria-disabled') === 'true') line += ' disabled';
    return line;
  }

  // Returns [{ line, kids }]; an element with no role of its own hands back its children.
  function build(node, all, inControl) {
    const out = [];
    const kids = node.nodeType === 1 && tagOf(node) === 'slot' && node.assignedNodes().length ? node.assignedNodes()
      : (node.shadowRoot || node).childNodes;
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
    if (s.display === 'none' || parseFloat(s.opacity) === 0 || el.getAttribute('aria-hidden') === 'true' || el.hasAttribute('inert')) return [];
    const r = el.getBoundingClientRect();
    const empty = r.width < 1 || r.height < 1;
    if (empty && s.overflow !== 'visible') return [];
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
  const json = fn => (...args) => {
    try {
      const v = fn(...args);
      return v && typeof v.then === 'function' ? v.then(JSON.stringify, e => JSON.stringify({ ok: false, error: String(e) })) : JSON.stringify(v);
    } catch (e) { return JSON.stringify({ ok: false, error: String(e) }); }
  };

  function readPage(opts) {
    const { filter = 'interactive', depth = 15, refId = null, maxChars = 20000 } = opts || {};
    let nodes;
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
    const tree = lines.join('\n');
    if (tree.length > maxChars) return { ok: false, error: 'tree is ' + tree.length + ' characters; pass a smaller depth, a ref_id, or use find' };
    return { ok: true, tree };
  }

  // ---- Risk --------------------------------------------------------------
  const RISK = [
    ['purchase', /\b(pay|buy|place order|order now|checkout|subscribe|confirm (order|purchase|payment)|book now)\b/i],
    ['send', /\b(send|post|publish|tweet|reply|submit (review|comment))\b/i],
    ['delete', /\b(delete|remove|cancel (order|subscription|booking)|deactivate|close account)\b/i],
    ['account', /\b(change password|update (email|phone)|sign out everywhere|i agree|accept (terms|all))\b/i]
  ];
  const submitOf = form => form && ([...form.elements].find(c => (c.type === 'submit' || c.type === 'image') && !c.disabled) || form.querySelector('input[type=image]'));
  function risk(el) {
    const t = actionable(el);
    const name = nameOf(t) || textOf(t);
    // aria-label can say something other than what is drawn, so check both.
    const words = [name, textOf(t), t.value && BUTTON_TYPES.has(t.type) ? t.value : '', t.title || ''].join(' | ');
    for (const [category, re] of RISK) if (re.test(words)) return { category, name };
    const form = t.form || null;
    if (form && (t.type === 'submit' || t.type === 'image') && [...form.elements].some(isSensitive)) return { category: 'account', name };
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
    }
    // Chat boxes send on Enter without a form.
    if ((editable(el) || tagOf(el) === 'textarea') && /\b(message|reply|comment|chat|post|tweet)\b/i.test(nameOf(el) + ' ' + (el.getAttribute('data-placeholder') || '')))
      return { category: 'send', name: nameOf(el) };
    return null;
  }
  const token = r => r ? r.category + '|' + r.name : null;
  // The approval is checked in the same turn as the click, so the page cannot
  // swap the target while the card is on screen.
  const unapproved = (r, approved) => r && token(r) !== approved ? { ok: false, needsApproval: true, category: r.category, name: r.name, token: token(r) } : null;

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

  function press(el, x, y) {
    const o = frameOffset(el);
    const init = { bubbles: true, cancelable: true, composed: true, clientX: x - o.x, clientY: y - o.y, view: el.ownerDocument.defaultView, button: 0 };
    const pointer = { ...init, pointerId: 1, pointerType: 'touch', isPrimary: true };
    el.dispatchEvent(new PointerEvent('pointerdown', { ...pointer, buttons: 1 }));
    el.dispatchEvent(new MouseEvent('mousedown', { ...init, buttons: 1 }));
    const f = closest(el, n => typeof n.focus === 'function' && natively(n));
    if (f) { quietKeyboard(f); f.focus({ preventScroll: true }); }
    else { const a = active(); if (a) a.blur(); }
    el.dispatchEvent(new PointerEvent('pointerup', pointer));
    el.dispatchEvent(new MouseEvent('mouseup', init));
    return init;
  }
  const activate = (el, init) => typeof el.click === 'function' ? el.click() : el.dispatchEvent(new MouseEvent('click', init));

  function click(target, kind, approved) {
    const { el, err } = resolve(target);
    if (err) return err;
    if (isHumanCheck(el)) return HUMAN;
    const point = typeof target === 'object';
    if (!point) {
      el.scrollIntoView({ block: 'center', inline: 'nearest', behavior: 'instant' });
      const cover = coveredBy(el);
      if (cover) return { ok: false, error: 'covered by ' + cover };
      if (el.disabled) return { ok: false, error: label(el) + ' is disabled' };
    }
    const ask = unapproved(risk(el), approved);
    if (ask) return ask;
    const c = point ? target : centre(el);
    // A ref names the control; the events start at the node under the finger inside it.
    const hit = point ? el : hitAt(c.x, c.y);
    const node = hit && contains(el, hit) ? hit : el;
    const about = info(actionable(el));
    let init = press(node, c.x, c.y);
    if (kind === 'long_press') node.dispatchEvent(new MouseEvent('contextmenu', { ...init, button: 2 }));
    else activate(node, init);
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

  function insert(el, text, clear) {
    quietKeyboard(el);
    el.focus({ preventScroll: true });
    if (editable(el)) {
      const doc = el.ownerDocument;
      if (clear) doc.execCommand('selectAll');
      const before = el.textContent;
      if (!doc.execCommand('insertText', false, text) || (text && el.textContent === before)) {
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
    const el = byRef(ref);
    if (!el) return STALE;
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

  const KEYCODES = { Enter: 13, Escape: 27, Tab: 9, Backspace: 8, ArrowUp: 38, ArrowDown: 40, ArrowLeft: 37, ArrowRight: 39 };
  async function pressKey(k, approved) {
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

  function scroll(target, direction, amount) {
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
    const before = horizontal ? box.scrollLeft : box.scrollTop;
    const by = (amount || 0.8) * size * (direction === 'up' || direction === 'left' ? -1 : 1);
    box.scrollBy({ [horizontal ? 'left' : 'top']: by, behavior: 'instant' });
    const after = horizontal ? box.scrollLeft : box.scrollTop;
    const max = horizontal ? box.scrollWidth - size : box.scrollHeight - size;
    return { ok: true, moved: Math.round(after - before), position: Math.round(after), max: Math.max(0, Math.round(max)) };
  }

  function pageText(maxChars = 12000) {
    const body = document.body;
    if (!body) return { ok: true, title: document.title, url: location.href, text: '' };
    const squash = s => (s || '').replace(/[ \t\u00a0]+/g, ' ').replace(/\s*\n\s*/g, '\n').trim();
    let text = squash((document.querySelector('main, [role=main]') || document.querySelector('article') || {}).innerText);
    if (text.length < 40) text = squash(body.innerText);
    const total = text.length;
    if (total > maxChars) text = text.slice(0, maxChars) + '\n(cut at ' + maxChars + ' of ' + total + ' characters)';
    return { ok: true, title: document.title, url: location.href, text };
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

  Object.assign(NS, {
    readPage: json(readPage),
    click: json(click),
    typeText: json(typeText),
    formInput: json(formInput),
    pressKey: json(pressKey),
    scroll: json(scroll),
    scrollTo: json(ref => { const el = byRef(ref); if (!el) return STALE; el.scrollIntoView({ block: 'center', inline: 'nearest', behavior: 'instant' }); return { ok: true, ...info(el) }; }),
    pageText: json(pageText),
    rectOf: json(ref => { const el = byRef(ref); return el ? { ok: true, ...rect(el) } : STALE; }),
    describe: json(ref => { const el = byRef(ref); return el ? { ok: true, ...info(el) } : STALE; }),
    describeActive: json(() => { const el = active(); return el ? { ok: true, ...info(el) } : { ok: false, error: 'no field is focused; click the field first' }; }),
    riskOf: json(target => { const { el, err } = resolve(target); if (err) return err; const r = risk(el); return { ok: true, category: r ? r.category : null, name: r ? r.name : nameOf(actionable(el)), token: token(r) }; }),
    riskOfEnter: json(() => { const el = active(); const r = el && enterRisk(el); return { ok: true, category: r ? r.category : null, name: r ? r.name : '', token: token(r || null) }; }),
    quietMs: json(() => ({ ok: true, ms: performance.now() - lastMutation })),
    state: json(() => ({ ok: true, href: location.href, mutations, doc: docToken })),
    viewport: json(() => { const v = window.visualViewport; return { ok: true, width: v.width, height: v.height, x: v.offsetLeft, y: v.offsetTop }; }),
    highlight: json(highlight),
    clearHighlight: json(clearHighlight)
  });
  window.__Saarthi = NS;
})();
