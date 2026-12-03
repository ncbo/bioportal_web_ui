import { Application } from '/node_modules/@hotwired/stimulus/dist/stimulus.js';

const identifier = 'label-ajax';
const root = document.getElementById('fixtures');
const BASE = 'http://purl.bioontology.org/ontology/TEST/';
let application;
let maxConcurrent;

function assert(condition, message) {
  if (!condition) throw new Error(message);
}

async function source(path) {
  const response = await fetch(path, { cache: 'no-store' });
  assert(response.ok, 'Cannot load ' + path);
  return response.text();
}

async function until(predicate, message) {
  const deadline = Date.now() + 3000;
  while (!predicate()) {
    assert(Date.now() < deadline, typeof message === 'function' ? message() : message);
    await new Promise((resolve) => setTimeout(resolve, 10));
  }
}

// Wait long enough for IntersectionObserver callbacks that should NOT happen.
function settle() {
  return new Promise((resolve) => requestAnimationFrame(() => requestAnimationFrame(() => setTimeout(resolve, 100))));
}

// jQuery.ajax stub: records each request; tests answer them with respond()/fail().
const ajax = {
  requests: [],
  pending() {
    return this.requests.filter((r) => r.state === 'pending');
  },
  ids() {
    return this.requests.map((r) => new URL(r.options.url, location.origin).searchParams.get('id'));
  },
  reset() {
    this.requests = [];
    this.failSynchronously = false;
  },
};

function installAjaxStub() {
  window.jQuery.ajax = (options) => {
    const request = { options, state: 'pending' };
    const finish = (state, callback, ...args) => {
      if (request.state !== 'pending') return;
      request.state = state;
      callback?.(...args);
      options.complete?.();
    };
    request.respond = (label) => finish('done', options.success, label);
    request.fail = () => finish('failed', options.error, {}, 'error');
    request.abort = () => finish('aborted', options.error, {}, 'abort');
    ajax.requests.push(request);
    if (ajax.failSynchronously) request.fail();
    return { abort: request.abort };
  };
}

function chip(iri, ontology = 'TEST') {
  const link = document.createElement('a');
  // As in ApplicationHelper#get_link_for_cls_ajax: href carries the language, the label URL does not.
  const classUrl = `/ontologies/${ontology}?p=classes&conceptid=${encodeURIComponent(iri)}`;
  link.href = classUrl + '&language=en';
  link.textContent = iri;
  link.dataset.controller = identifier;
  link.dataset.labelAjaxClsIdValue = iri;
  link.dataset.labelAjaxOntologyAcronymValue = ontology;
  link.dataset.labelAjaxAjaxUrlValue = '/ajax/classes/label?language=en';
  link.dataset.labelAjaxClsIdUrlValue = classUrl;
  return link;
}

// Mirror ListItemsShowMoreComponent: `visible` chips shown, the rest wrapped in d-none spans.
function showMoreList(visible, hidden, prefix = 'C') {
  const list = document.createElement('div');
  const chips = [];
  for (let i = 0; i < visible + hidden; i++) {
    const link = chip(`${BASE}${prefix}${i}`);
    chips.push(link);
    if (i < visible) {
      list.appendChild(link);
    } else {
      const span = document.createElement('span');
      span.className = 'd-none';
      span.appendChild(link);
      list.appendChild(span);
    }
  }
  root.appendChild(list);
  return { list, chips };
}

function connected(element) {
  return application.getControllerForElementAndIdentifier(element, identifier);
}

async function mounted(chips) {
  await until(() => chips.every(connected), 'Controllers did not connect');
  await settle();
}

async function respondAll(label = (id) => 'Label ' + id.split('/').pop()) {
  // Answer in waves: each answer frees a slot for a queued chip.
  while (ajax.pending().length > 0) {
    for (const request of ajax.pending()) {
      request.respond(label(new URL(request.options.url, location.origin).searchParams.get('id')));
    }
    await settle();
  }
}

async function onlyVisibleChipsRequest() {
  const { chips } = showMoreList(5, 40);
  await mounted(chips);
  assert(ajax.requests.length === 5, `Expected 5 requests on load, got ${ajax.requests.length}`);
  const ids = ajax.ids();
  assert(
    chips.slice(0, 5).every((c) => ids.includes(c.dataset.labelAjaxClsIdValue)),
    'The visible chips must be requested',
  );
  await respondAll();
  assert(
    chips.slice(0, 5).every((c) => c.classList.contains('ajax-modified-cls') && c.textContent.startsWith('Label ')),
    'Visible chips must show their labels',
  );
  assert(ajax.requests.length === 5, 'Hidden chips must not be requested');
}

async function seeMoreLoadsHiddenChips() {
  const { list, chips } = showMoreList(5, 10);
  await mounted(chips);
  await respondAll();
  assert(ajax.requests.length === 5, 'Only visible chips before "See more"');
  list.querySelectorAll('.d-none').forEach((span) => span.classList.remove('d-none'));
  await until(
    () => ajax.pending().length === maxConcurrent,
    () => `Revealed chips must request their labels: ${ajax.pending().length} pending`,
  );
  await respondAll();
  assert(ajax.requests.length === 15, `Each revealed chip must request once, got ${ajax.requests.length - 5}`);
  assert(
    chips.every((c) => c.classList.contains('ajax-modified-cls')),
    'All chips must be resolved after "See more"',
  );
}

async function scrolledChipsLoadOnScroll() {
  const scroller = document.createElement('div');
  scroller.style.cssText = 'height: 100px; overflow: auto;';
  const near = chip(BASE + 'near');
  const spacer = document.createElement('div');
  spacer.style.height = '3000px';
  const far = chip(BASE + 'far');
  scroller.append(near, spacer, far);
  root.appendChild(scroller);
  await mounted([near, far]);
  assert(ajax.requests.length === 1 && ajax.ids()[0] === BASE + 'near', 'Only the chip in view must load');
  scroller.scrollTop = scroller.scrollHeight;
  await until(() => ajax.requests.length === 2, 'Scrolled-to chip must request its label');
  assert(ajax.ids()[1] === BASE + 'far', 'The second request must be for the scrolled-to chip');
  await respondAll();
}

async function concurrencyIsCapped() {
  const { chips } = showMoreList(20, 0);
  await mounted(chips);
  assert(ajax.pending().length === maxConcurrent, `Expected ${maxConcurrent} in flight, got ${ajax.pending().length}`);
  assert(ajax.requests.length === maxConcurrent, 'Queued chips must wait for a free slot');
  ajax.pending()[0].respond('First');
  assert(ajax.requests.length === maxConcurrent + 1, 'A finished request must start the next queued chip');
  ajax.pending()[0].fail();
  assert(ajax.requests.length === maxConcurrent + 2, 'A failed request must also free its slot');
  let peak = 0;
  while (ajax.pending().length > 0) {
    peak = Math.max(peak, ajax.pending().length);
    ajax.pending()[0].respond('Label');
  }
  assert(peak <= maxConcurrent, `Never more than ${maxConcurrent} at once, saw ${peak}`);
  assert(ajax.requests.length === 20, `Every visible chip must eventually load, got ${ajax.requests.length}`);
  assert(
    chips.filter((c) => c.classList.contains('ajax-error')).length === 1,
    'Exactly the failed chip is marked as an error',
  );
}

async function removedChipsFreeTheirSlots() {
  const { list, chips } = showMoreList(12, 0);
  await mounted(chips);
  const inFlight = chips.slice(0, maxConcurrent);
  assert(ajax.pending().length === maxConcurrent, 'Slots must be full');
  inFlight.forEach((c) => c.remove());
  await until(() => inFlight.every((c) => !connected(c)), 'Removed chips must disconnect');
  assert(
    ajax.requests.filter((r) => r.state === 'aborted').length === maxConcurrent,
    'Removed chips must abort their requests',
  );
  assert(ajax.pending().length === maxConcurrent, 'Queued chips must take over the freed slots');
  assert(
    inFlight.every((c) => !c.classList.contains('ajax-error')),
    'An aborted request must not mark the chip as an error',
  );
  list.remove();
  await settle();
  assert(ajax.pending().length === 0, 'Removing the page must abort everything');
  assert(ajax.requests.length === 12, 'Removed queued chips must never request');
}

async function otherNamespacesStillResolve() {
  // Imported (MIREOT) terms and vocabulary IRIs use other ontologies' namespaces.
  const iris = [
    'http://purl.obolibrary.org/obo/GO_0008150',
    'http://www.w3.org/2002/07/owl#Class',
    'http://purl.bioontology.org/ontology/RXNORM/161',
    'https://example.org/term/1',
  ];
  const chips = iris.map((iri) => chip(iri, 'UBERON'));
  root.append(...chips);
  await mounted(chips);
  const ids = ajax.ids();
  assert(
    iris.every((iri) => ids.includes(iri)),
    'Every visible IRI must be looked up whatever its namespace',
  );
  assert(
    ajax.requests.every((r) => new URL(r.options.url, location.origin).searchParams.get('ontology') === 'UBERON'),
    'Lookups use the page ontology',
  );
  await respondAll();
}

async function identicalChipsShareOneLabel() {
  // #fillIdenticalIds labels every link with the same href; a copy must not request again.
  const first = chip(BASE + 'same');
  const hiddenCopy = chip(BASE + 'same');
  const span = document.createElement('span');
  span.className = 'd-none';
  span.appendChild(hiddenCopy);
  root.append(first, span);
  await mounted([first, hiddenCopy]);
  assert(ajax.requests.length === 1, 'Only the visible copy requests');
  ajax.pending()[0].respond('Shared label');
  assert(hiddenCopy.textContent === 'Shared label', 'The copy must receive the label');
  span.classList.remove('d-none');
  await settle();
  assert(ajax.requests.length === 1, 'A copy that already has its label must not request when revealed');
}

// Shaped like ConceptsController#show_label: a LabelFetcherComponent frame whose anchor links to the class page.
function labelResponse(link, label) {
  const frame = document.createElement('turbo-frame');
  frame.id = link.dataset.labelAjaxClsIdValue + '_label';
  frame.innerHTML =
    '<span><div class="chip-button-component-container" data-controller="tooltip">' +
    '<a class="chip_button_container_clickable" target="_top"></a></div></span>';
  const anchor = frame.querySelector('a');
  anchor.setAttribute('href', link.getAttribute('href'));
  anchor.textContent = label;
  return frame.outerHTML;
}

async function responseMarkupIsNotRelabelled() {
  const first = chip(BASE + 'framed');
  const copy = chip(BASE + 'framed');
  const span = document.createElement('span');
  span.className = 'd-none';
  span.appendChild(copy);
  root.append(first, span);
  await mounted([first, copy]);
  assert(ajax.requests.length === 1, 'Only the visible chip requests');
  ajax.pending()[0].respond(labelResponse(first, 'Framed label'));
  for (const link of [first, copy]) {
    assert(link.querySelectorAll('turbo-frame').length === 1, 'Each chip must hold exactly one response frame');
    assert(link.querySelectorAll('a').length === 1, 'Each chip must hold exactly one response anchor');
    assert(link.textContent === 'Framed label', 'Each chip must show the label');
  }
}

async function removingAListStartsNothingMore() {
  const { list, chips } = showMoreList(30, 0);
  await mounted(chips);
  assert(ajax.requests.length === maxConcurrent, 'Slots must be full with the rest queued');
  list.remove();
  await until(() => chips.every((c) => !connected(c)), 'Removed chips must disconnect');
  assert(
    ajax.requests.length === maxConcurrent,
    `Detached queued chips must not start, got ${ajax.requests.length} requests`,
  );
  assert(ajax.pending().length === 0, 'Removing the list must abort its requests');
}

async function scrolledAwayChipsLeaveTheQueue() {
  const scroller = document.createElement('div');
  scroller.style.cssText = 'height: 200px; overflow: auto;';
  const chips = [];
  for (let i = 0; i < 40; i++) {
    const link = chip(`${BASE}S${i}`);
    link.style.cssText = 'display: block; max-width: none; height: 20px;';
    chips.push(link);
    scroller.appendChild(link);
  }
  root.appendChild(scroller);
  await mounted(chips);
  const firstView = ajax.ids();
  assert(ajax.pending().length === maxConcurrent, 'The first visible chips fill the slots');
  // Scroll the queued (not yet started) chips out of view; the newly visible ones must go first.
  scroller.scrollTop = 600;
  await settle();
  const inView = new Set(
    chips
      .filter((c) => {
        const box = c.getBoundingClientRect();
        const view = scroller.getBoundingClientRect();
        // IntersectionObserver counts a chip touching the edge as intersecting.
        return box.bottom >= view.top && box.top <= view.bottom;
      })
      .map((c) => c.dataset.labelAjaxClsIdValue),
  );
  ajax.pending().forEach((r) => r.respond('Label'));
  await settle();
  const next = ajax.ids().slice(firstView.length);
  assert(next.length > 0, 'Freed slots must start chips in view');
  assert(
    next.every((id) => inView.has(id)),
    `Only chips in view may start after scrolling, got ${next.map((id) => id.split('/').pop()).join(', ')}`,
  );
  await respondAll();
  assert(
    chips
      .filter((c) => !inView.has(c.dataset.labelAjaxClsIdValue) && !firstView.includes(c.dataset.labelAjaxClsIdValue))
      .every((c) => !c.classList.contains('ajax-modified-cls')),
    'Chips scrolled past before their turn must stay unrequested',
  );
}

async function synchronousFailuresDoNotStall() {
  ajax.failSynchronously = true;
  const { chips } = showMoreList(30, 0);
  await mounted(chips);
  assert(ajax.requests.length === 30, `Every visible chip must be tried, got ${ajax.requests.length}`);
  assert(ajax.pending().length === 0, 'Nothing may stay in flight');
  assert(
    chips.every((c) => c.classList.contains('ajax-error') && connected(c).request == null),
    'Failed chips are marked and hold no request',
  );
}

async function resolvedChipsDoNotReload() {
  const link = chip(BASE + 'cached');
  link.classList.add('ajax-modified-cls');
  link.textContent = 'Cached label';
  root.appendChild(link);
  await mounted([link]);
  assert(ajax.requests.length === 0, 'A chip restored with its label must not request again');
  assert(link.textContent === 'Cached label', 'The restored label must be kept');
}

async function run() {
  const results = [];
  const errors = [];
  window.labelAjaxTestResults = { done: false, results };
  const capture = (event) => errors.push(event.message || String(event.reason));
  window.addEventListener('error', capture);
  window.addEventListener('unhandledrejection', capture);
  const urls = [];
  try {
    assert(typeof window.jQuery === 'function', 'jQuery from node_modules must load first');
    // IntersectionObserver does not report while the page is hidden.
    if (document.visibilityState !== 'visible') {
      document.querySelector('#status').textContent = 'Waiting for the tab to become visible…';
      await new Promise((resolve) =>
        document.addEventListener('visibilitychange', function onVisible() {
          if (document.visibilityState !== 'visible') return;
          document.removeEventListener('visibilitychange', onVisible);
          resolve();
        }),
      );
    }
    window.ajax_process_timeout = 20;
    installAjaxStub();
    // Import the production controller, resolving its npm and relative imports for a static server.
    const stimulusURL = location.origin + '/node_modules/@hotwired/stimulus/dist/stimulus.js';
    const useAjaxURL = location.origin + '/app/javascript/mixins/useAjax.js';
    const code = (await source('/app/javascript/controllers/label_ajax_controller.js'))
      .replace(/(["'])@hotwired\/stimulus\1/, JSON.stringify(stimulusURL))
      .replace(/(["'])\.\.\/mixins\/useAjax\1/, JSON.stringify(useAjaxURL));
    const controllerURL = URL.createObjectURL(new Blob([code], { type: 'text/javascript' }));
    urls.push(controllerURL);
    const module = await import(controllerURL);
    maxConcurrent = module.MAX_CONCURRENT_REQUESTS;
    assert(Number.isInteger(maxConcurrent) && maxConcurrent > 0, 'The concurrency cap must be exported');
    application = Application.start(root);
    application.handleError = (error) => errors.push(error.message);
    application.register(identifier, module.default);
    for (const test of [
      onlyVisibleChipsRequest,
      seeMoreLoadsHiddenChips,
      scrolledChipsLoadOnScroll,
      concurrencyIsCapped,
      removedChipsFreeTheirSlots,
      otherNamespacesStillResolve,
      identicalChipsShareOneLabel,
      resolvedChipsDoNotReload,
      scrolledAwayChipsLeaveTheQueue,
      synchronousFailuresDoNotStall,
      responseMarkupIsNotRelabelled,
      removingAListStartsNothingMore,
    ]) {
      const item = document.createElement('li');
      document.querySelector('#results').appendChild(item);
      errors.length = 0;
      ajax.reset();
      try {
        await test();
        assert(errors.length === 0, errors.join('; '));
        results.push({ label: test.name, passed: true });
        item.textContent = test.name + ': PASS';
      } catch (error) {
        results.push({ label: test.name, passed: false, error: error.message, errors: [...errors] });
        item.textContent = test.name + ': FAIL — ' + error.message;
      } finally {
        root.replaceChildren();
        await settle();
        // Leave no request behind for the next case.
        ajax.pending().forEach((r) => r.abort());
      }
    }
  } catch (error) {
    results.push({ label: 'Test setup', passed: false, error: error.message });
  } finally {
    application?.stop();
    urls.forEach((url) => URL.revokeObjectURL(url));
    window.removeEventListener('error', capture);
    window.removeEventListener('unhandledrejection', capture);
  }
  const passed = results.filter((result) => result.passed).length;
  document.querySelector('#status').textContent = `${passed}/${results.length} cases passed`;
  window.labelAjaxTestResults.done = true;
}

run();
