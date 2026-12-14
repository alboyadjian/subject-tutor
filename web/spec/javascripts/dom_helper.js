/**
 * Minimal DOM stub for testing feedback.js in Node without external packages.
 */

/**
 * Represents a DOM text node.
 */
export class FakeTextNode {
  /**
   * Creates a text node.
   * @param {string} text Text content.
   */
  constructor(text) {
    this.nodeType = 3;
    this.textContent = String(text);
    this.parentNode = null;
  }

  /**
   * Clones this text node.
   * @return {FakeTextNode} Cloned text node.
   */
  cloneNode() {
    return new FakeTextNode(this.textContent);
  }

  /**
   * Removes this node from its parent.
   * @return {void}
   */
  remove() {
    if (!this.parentNode) {
      return;
    }
    this.parentNode.children = this.parentNode.children.filter((c) => c !== this);
    this.parentNode = null;
  }
}

/**
 * Checks whether an element matches a single simple CSS selector.
 * @param {FakeElement} el Target element.
 * @param {string} selector Simple CSS selector.
 * @return {boolean} True when matched.
 */
function matchesSimpleSelector(el, selector) {
  const s = selector.trim();
  if (!s) {
    return false;
  }
  if (s.startsWith('#')) {
    return el.getAttribute('id') === s.slice(1);
  }
  if (s.startsWith('.')) {
    return el.classList.has(s.slice(1));
  }
  if (s === '[data-feedback-redact]') {
    return el.hasAttribute('data-feedback-redact');
  }
  if (s === '[class*="feedback-item-"]') {
    return Array.from(el.classList).some((c) => c.includes('feedback-item-'));
  }
  if (s === 'input[type="password"]') {
    return el.tagName === 'INPUT' && String(el.type).toLowerCase() === 'password';
  }
  if (s === 'input[name="_csrf"]') {
    return el.tagName === 'INPUT' && el.getAttribute('name') === '_csrf';
  }
  if (s === 'input[name="website"]') {
    return el.tagName === 'INPUT' && el.getAttribute('name') === 'website';
  }
  if (s === 'button[type="submit"]') {
    return el.tagName === 'BUTTON' && el.getAttribute('type') === 'submit';
  }
  if (s === 'annotation[encoding="application/x-tex"]') {
    return el.tagName === 'ANNOTATION' && el.getAttribute('encoding') === 'application/x-tex';
  }
  return el.tagName === s.toUpperCase();
}

/**
 * Checks whether an element matches a comma-separated CSS selector list.
 * @param {FakeElement} el Target element.
 * @param {string} selector Selector or comma-separated selectors.
 * @return {boolean} True when any selector matches.
 */
function matchesSelectorList(el, selector) {
  return selector.split(',').some((part) => matchesSimpleSelector(el, part));
}

/**
 * Represents a minimal DOM element with live form control state.
 */
export class FakeElement {
  /**
   * Creates an element.
   * @param {string} tagName HTML tag name.
   * @param {object=} attrs Initial attributes.
   */
  constructor(tagName, attrs = {}) {
    this.nodeType = 1;
    this.tagName = tagName.toUpperCase();
    this.attributes = { ...attrs };
    this.children = [];
    this.parentNode = null;
    this.listeners = {};
    this.dataset = {};

    const classAttr = this.attributes.class || '';
    const classSet = new Set(classAttr.split(/\s+/).filter(Boolean));
    this.classList = {
      add: (...names) => names.forEach((n) => classSet.add(n)),
      contains: (name) => classSet.has(name),
      has: (name) => classSet.has(name),
      remove: (...names) => names.forEach((n) => classSet.delete(n)),
      [Symbol.iterator]: () => classSet[Symbol.iterator](),
    };
    this.type = this.attributes.type || '';
    this.value = this.attributes.value || '';
    this.checked = Boolean(this.attributes.checked);
    this.hidden = Object.prototype.hasOwnProperty.call(this.attributes, 'hidden');
    this.disabled = false;
    this.selectedIndex = 0;
    this.options = [];
    this.selectedOptions = [];

    Object.entries(this.attributes).forEach(([k, v]) => {
      if (k.startsWith('data-')) {
        const camel = k.slice(5).replace(/-([a-z])/g, (_, c) => c.toUpperCase());
        this.dataset[camel] = v;
      }
    });
  }

  /**
   * Appends child nodes to this element.
   * @param {...(FakeElement|FakeTextNode|string)} nodes Nodes to append.
   * @return {FakeElement} This element.
   */
  append(...nodes) {
    nodes.forEach((node) => {
      const child = typeof node === 'string' ? new FakeTextNode(node) : node;
      child.parentNode = this;
      this.children.push(child);
    });
    return this;
  }

  /**
   * Gets an attribute value.
   * @param {string} name Attribute name.
   * @return {?string} Attribute value or null.
   */
  getAttribute(name) {
    return Object.prototype.hasOwnProperty.call(this.attributes, name) ?
      this.attributes[name] :
      null;
  }

  /**
   * Checks whether an attribute exists.
   * @param {string} name Attribute name.
   * @return {boolean} True if present.
   */
  hasAttribute(name) {
    return Object.prototype.hasOwnProperty.call(this.attributes, name);
  }

  /**
   * Sets an attribute value.
   * @param {string} name Attribute name.
   * @param {string} value Attribute value.
   * @return {void}
   */
  setAttribute(name, value) {
    this.attributes[name] = String(value);
  }

  /**
   * Gets or sets className.
   * @return {string} Space-separated classes.
   */
  get className() {
    return Array.from(this.classList).join(' ');
  }

  /**
   * Sets className and updates classList.
   * @param {string} value Space-separated classes.
   */
  set className(value) {
    const tokens = String(value).split(/\s+/).filter(Boolean);
    Array.from(this.classList).forEach((existing) => this.classList.remove(existing));
    this.classList.add(...tokens);
    this.attributes.class = this.className;
  }

  /**
   * Computes concatenated textContent of descendants.
   * @return {string} Combined text content.
   */
  get textContent() {
    return this.children.map((c) => c.textContent).join('');
  }

  /**
   * Replaces children with a single text node.
   * @param {string} value New text content.
   */
  set textContent(value) {
    this.children = value ? [new FakeTextNode(value)] : [];
  }

  /**
   * Checks whether this element matches a selector.
   * @param {string} selector CSS selector.
   * @return {boolean} True if matched.
   */
  matches(selector) {
    return matchesSelectorList(this, selector);
  }

  /**
   * Finds the nearest ancestor (or self) matching a selector.
   * @param {string} selector CSS selector.
   * @return {?FakeElement} Matching element or null.
   */
  closest(selector) {
    let cursor = this;
    while (cursor) {
      if (cursor.nodeType === 1 && cursor.matches(selector)) {
        return cursor;
      }
      cursor = cursor.parentNode;
    }
    return null;
  }

  /**
   * Queries all matching descendants in document order.
   * @param {string} selector CSS selector.
   * @return {Array<FakeElement>} Matching elements.
   */
  querySelectorAll(selector) {
    const results = [];
    const visit = (node) => {
      node.children.forEach((child) => {
        if (child.nodeType === 1) {
          if (child.matches(selector)) {
            results.push(child);
          }
          visit(child);
        }
      });
    };
    visit(this);
    return results;
  }

  /**
   * Queries the first matching descendant.
   * @param {string} selector CSS selector.
   * @return {?FakeElement} First match or null.
   */
  querySelector(selector) {
    return this.querySelectorAll(selector)[0] || null;
  }

  /**
   * Clones this element (note: intentionally resets live .value to initial attribute
   * just like real DOM cloneNode on input/textarea).
   * @param {boolean=} deep Whether to clone descendants.
   * @return {FakeElement} Cloned element.
   */
  cloneNode(deep = false) {
    const copy = new FakeElement(this.tagName, this.attributes);
    if (deep) {
      this.children.forEach((child) => {
        copy.append(child.cloneNode(true));
      });
    }
    return copy;
  }

  /**
   * Replaces this node in its parent with another node.
   * @param {FakeElement|FakeTextNode} replacement Replacement node.
   * @return {void}
   */
  replaceWith(replacement) {
    if (!this.parentNode) {
      return;
    }
    const idx = this.parentNode.children.indexOf(this);
    if (idx !== -1) {
      replacement.parentNode = this.parentNode;
      this.parentNode.children.splice(idx, 1, replacement);
      this.parentNode = null;
    }
  }

  /**
   * Removes this element from its parent.
   * @return {void}
   */
  remove() {
    if (!this.parentNode) {
      return;
    }
    this.parentNode.children = this.parentNode.children.filter((c) => c !== this);
    this.parentNode = null;
  }

  /**
   * Registers an event listener.
   * @param {string} type Event type.
   * @param {Function} listener Callback.
   * @return {void}
   */
  addEventListener(type, listener) {
    this.listeners[type] = this.listeners[type] || [];
    this.listeners[type].push(listener);
  }

  /**
   * Dispatches an event to registered listeners.
   * @param {object} event Event object.
   * @return {Promise<void>} Resolves after all listeners complete.
   */
  async dispatchEvent(event) {
    const list = this.listeners[event.type] || [];
    for (const listener of list) {
      await listener(event);
    }
  }
}

/**
 * Represents a minimal DOM document.
 */
export class FakeDocument {
  /**
   * Creates a document with a root body element.
   */
  constructor() {
    this.body = new FakeElement('body');
    this.listeners = {};
  }

  /**
   * Registers a document-level event listener.
   * @param {string} type Event type.
   * @param {Function} listener Callback.
   * @return {void}
   */
  addEventListener(type, listener) {
    this.listeners[type] = this.listeners[type] || [];
    this.listeners[type].push(listener);
  }

  /**
   * Dispatches a document-level event.
   * @param {object} event Event object.
   * @return {Promise<void>} Resolves after listeners complete.
   */
  async dispatchEvent(event) {
    const list = this.listeners[event.type] || [];
    for (const listener of list) {
      await listener(event);
    }
  }

  /**
   * Creates a new element.
   * @param {string} tagName Tag name.
   * @param {object=} attrs Attributes.
   * @return {FakeElement} New element.
   */
  createElement(tagName, attrs = {}) {
    return new FakeElement(tagName, attrs);
  }

  /**
   * Creates a text node.
   * @param {string} text Text content.
   * @return {FakeTextNode} New text node.
   */
  createTextNode(text) {
    return new FakeTextNode(text);
  }

  /**
   * Queries all matching elements in the document body.
   * @param {string} selector CSS selector.
   * @return {Array<FakeElement>} Matching elements.
   */
  querySelectorAll(selector) {
    return this.body.querySelectorAll(selector);
  }

  /**
   * Queries the first matching element in the document body.
   * @param {string} selector CSS selector.
   * @return {?FakeElement} Matching element or null.
   */
  querySelector(selector) {
    return this.body.querySelector(selector);
  }
}

/**
 * Creates an in-memory localStorage stub.
 * @return {object} Storage implementation.
 */
export function createMemoryStorage() {
  const map = new Map();
  return {
    getItem(key) {
      return map.has(key) ? map.get(key) : null;
    },
    setItem(key, value) {
      map.set(key, String(value));
    },
  };
}
