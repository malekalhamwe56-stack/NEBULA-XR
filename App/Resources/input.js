// Runs in an isolated content world: pages cannot see or change it.
(function () {
  if (window.__nxInput) return;
  let hovered = null;

  // x and y arrive as fractions of the window, so page zoom does not matter.
  function locate(fx, fy) {
    let x = fx * window.innerWidth, y = fy * window.innerHeight;
    let el = document.elementFromPoint(x, y);
    while (el) {
      if (el.shadowRoot) {
        const inner = el.shadowRoot.elementFromPoint(x, y);
        if (inner && inner !== el) { el = inner; continue; }
      }
      if (el.tagName === 'IFRAME') {
        let doc = null;
        try { doc = el.contentDocument; } catch (e) {}
        if (doc) {
          const r = el.getBoundingClientRect();
          const inner = doc.elementFromPoint(x - r.left, y - r.top);
          if (inner) { x -= r.left; y -= r.top; el = inner; continue; }
        }
      }
      break;
    }
    return { el: el, x: x, y: y };
  }

  function fire(el, type, x, y, buttons) {
    const Ctor = type.startsWith('pointer') && window.PointerEvent ? PointerEvent : MouseEvent;
    const enterLeave = /enter$|leave$/.test(type);
    return el.dispatchEvent(new Ctor(type, {
      bubbles: !enterLeave, cancelable: !enterLeave, composed: true,
      clientX: x, clientY: y, button: 0, buttons: buttons || 0,
      detail: type === 'click' ? 1 : 0,
      pointerId: 1, pointerType: 'mouse', isPrimary: true
    }));
  }

  function deepActive() {
    let a = document.activeElement;
    for (;;) {
      if (a && a.shadowRoot && a.shadowRoot.activeElement) { a = a.shadowRoot.activeElement; continue; }
      if (a && a.tagName === 'IFRAME') {
        try {
          if (a.contentDocument && a.contentDocument.activeElement) { a = a.contentDocument.activeElement; continue; }
        } catch (e) {}
      }
      return a;
    }
  }

  // Another site's frame: the app finds it and repeats the call inside it.
  function frame(p) {
    const r = p.el.getBoundingClientRect();
    return JSON.stringify({ src: p.el.src || '', x: (p.x - r.left) / r.width, y: (p.y - r.top) / r.height });
  }

  function editable(el) {
    return !!el && (el.isContentEditable || /^(INPUT|TEXTAREA)$/.test(el.tagName));
  }

  function key(el, type, k, code) {
    const name = /^[a-z]$/i.test(k) ? 'Key' + k.toUpperCase() : /^[0-9]$/.test(k) ? 'Digit' + k : k === ' ' ? 'Space' : k;
    return el.dispatchEvent(new KeyboardEvent(type, {
      key: k, code: name, keyCode: code, which: code, bubbles: true, cancelable: true, composed: true
    }));
  }

  // Some buttons, such as YouTube's "skip", only accept a real finger.
  function wantsFinger(el) {
    return !!el.closest('[class*="ytp-skip-ad"], [class*="ytp-ad-skip-button"]');
  }

  window.__nxInput = {
    // Whether the thing under the pointer needs a real finger. Does not disturb the page.
    finger: function (fx, fy) {
      const p = locate(fx, fy);
      if (!p.el) return 'no';
      if (p.el.tagName === 'IFRAME') return frame(p);
      return wantsFinger(p.el) ? 'finger' : 'no';
    },

    // Returns what is under the pointer, so the glasses can draw the right pointer.
    move: function (fx, fy) {
      const p = locate(fx, fy);
      if (!p.el) return 'arrow';
      if (p.el.tagName === 'IFRAME') return frame(p);
      if (p.el !== hovered) {
        if (hovered && hovered.isConnected) {
          fire(hovered, 'pointerout', p.x, p.y);
          fire(hovered, 'mouseout', p.x, p.y);
        }
        hovered = p.el;
        fire(p.el, 'pointerover', p.x, p.y);
        fire(p.el, 'mouseover', p.x, p.y);
      }
      fire(p.el, 'pointermove', p.x, p.y);
      fire(p.el, 'mousemove', p.x, p.y);
      if (wantsFinger(p.el)) return 'finger';
      if (editable(p.el)) return 'text';
      return p.el.closest('a[href],button,select,label,summary,[role=button],[role=link],[role=tab],[onclick]') ? 'link' : 'arrow';
    },

    // Returns 'text' when a text box got the focus, and 'touch' when a real touch is needed.
    click: function (fx, fy) {
      const p = locate(fx, fy);
      if (!p.el) return 'none';
      if (p.el.tagName === 'IFRAME') return frame(p);
      fire(p.el, 'pointerdown', p.x, p.y, 1);
      const proceed = fire(p.el, 'mousedown', p.x, p.y, 1);
      if (proceed) {
        const f = p.el.closest('input,textarea,select,button,a[href],[tabindex],[contenteditable]');
        if (f) f.focus({ preventScroll: true });
        else if (document.activeElement && document.activeElement.blur) document.activeElement.blur();
      }
      fire(p.el, 'pointerup', p.x, p.y, 0);
      fire(p.el, 'mouseup', p.x, p.y, 0);
      fire(p.el, 'click', p.x, p.y, 0);
      if (wantsFinger(p.el)) return 'touch';
      return editable(deepActive()) ? 'text' : 'ok';
    },

    scroll: function (fx, fy, dx, dy) {
      const p = locate(fx, fy);
      let el = p.el;
      if (el && el.tagName === 'IFRAME') return frame(p);
      while (el) {
        const s = el.ownerDocument.defaultView.getComputedStyle(el);
        const canY = el.scrollHeight > el.clientHeight + 1 && /auto|scroll|overlay/.test(s.overflowY);
        const canX = el.scrollWidth > el.clientWidth + 1 && /auto|scroll|overlay/.test(s.overflowX);
        if ((canY && dy) || (canX && dx)) {
          const t = el.scrollTop, l = el.scrollLeft;
          el.scrollTop += dy;
          el.scrollLeft += dx;
          if (el.scrollTop !== t || el.scrollLeft !== l) return 'ok';
        }
        el = el.parentElement || (el.getRootNode && el.getRootNode().host) || null;
      }
      window.scrollBy(dx, dy);
      return 'ok';
    },

    // 'typed' into a text box, 'frame' when another site's frame has the focus, else 'free'.
    // A free key is offered to the page as a shortcut when asked.
    type: function (text, shortcut) {
      const el = deepActive();
      if (el && el.tagName === 'IFRAME') return 'frame';
      if (!editable(el)) {
        if (shortcut && text.length === 1) {
          const to = el || document.body, code = text.toUpperCase().charCodeAt(0);
          key(to, 'keydown', text, code);
          key(to, 'keyup', text, code);
        }
        return 'free';
      }
      if (el.ownerDocument.execCommand('insertText', false, text)) return 'typed';
      if ('value' in el) {
        const s = el.selectionStart == null ? el.value.length : el.selectionStart;
        const e = el.selectionEnd == null ? s : el.selectionEnd;
        el.value = el.value.slice(0, s) + text + el.value.slice(e);
        try { el.setSelectionRange(s + text.length, s + text.length); } catch (err) {}
        el.dispatchEvent(new InputEvent('input', { bubbles: true, data: text, inputType: 'insertText' }));
      }
      return 'typed';
    },

    backspace: function () {
      const el = deepActive();
      if (!editable(el)) return;
      if (!key(el, 'keydown', 'Backspace', 8)) return;
      if (!el.ownerDocument.execCommand('delete') && 'value' in el) {
        el.value = el.value.slice(0, -1);
        el.dispatchEvent(new InputEvent('input', { bubbles: true, inputType: 'deleteContentBackward' }));
      }
      key(el, 'keyup', 'Backspace', 8);
    },

    enter: function () {
      const el = deepActive();
      if (!editable(el)) return;
      const proceed = key(el, 'keydown', 'Enter', 13);
      if (proceed) {
        if (el.tagName === 'TEXTAREA' || el.isContentEditable) {
          el.ownerDocument.execCommand('insertText', false, '\n');
        } else if (el.form) {
          if (el.form.requestSubmit) el.form.requestSubmit(); else el.form.submit();
        }
      }
      key(el, 'keyup', 'Enter', 13);
    }
  };
})();
