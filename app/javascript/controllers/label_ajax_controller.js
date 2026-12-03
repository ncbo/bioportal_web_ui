/* global jQuery, ajax_process_timeout */
import { Controller } from '@hotwired/stimulus';
import useAjax from '../mixins/useAjax';

// A chip waits in a shared queue while it is in view and leaves it when scrolled or hidden away;
// the queue runs at most MAX_CONCURRENT_REQUESTS label requests at a time.
export const MAX_CONCURRENT_REQUESTS = 6;

const queue = [];
const active = new Set();
const controllers = new WeakMap();
let observer;
let starting = false;

function visibilityObserver() {
  if (observer === undefined) {
    observer =
      'IntersectionObserver' in window
        ? new IntersectionObserver((entries) => {
            entries.forEach((entry) => {
              const controller = controllers.get(entry.target);
              if (entry.isIntersecting) {
                controller?.enqueue();
              } else {
                controller?.dequeue();
              }
            });
          })
        : null;
  }
  return observer;
}

function startQueued() {
  // A request that completes synchronously calls back in here; the running loop picks up the next chip.
  if (starting) return;
  starting = true;
  try {
    while (active.size < MAX_CONCURRENT_REQUESTS && queue.length > 0) {
      queue.shift().start();
    }
  } finally {
    starting = false;
  }
}

// Connects to data-controller="label-ajax"
export default class extends Controller {
  static values = {
    clsId: String,
    ontologyAcronym: String,
    ajaxUrl: String,
    clsIdUrl: String,
  };

  connect() {
    this.linkA = jQuery(this.element);
    if (this.#resolved()) return;

    controllers.set(this.element, this);
    const io = visibilityObserver();
    if (io) {
      io.observe(this.element);
    } else {
      this.enqueue();
    }
  }

  disconnect() {
    this.#stopObserving();
    this.dequeue();
    this.abort();
  }

  enqueue() {
    if (this.request || queue.includes(this)) return;
    queue.push(this);
    startQueued();
  }

  dequeue() {
    const index = queue.indexOf(this);
    if (index !== -1) queue.splice(index, 1);
  }

  start() {
    this.#stopObserving();
    // A removed subtree disconnects one chip at a time, so queued chips may already be detached.
    // A chip with the same IRI may have filled this one already.
    if (!this.element.isConnected || this.#resolved()) return;

    this.cls_id = this.clsIdValue;
    this.ont_acronym = this.ontologyAcronymValue;

    let ajax_uri = new URL(this.ajaxUrlValue, document.location.origin);

    ajax_uri.searchParams.set('ontology', this.ont_acronym);
    ajax_uri.searchParams.set('id', this.cls_id);

    active.add(this);
    const request = useAjax({
      url: ajax_uri.pathname + ajax_uri.search,
      timeout: ajax_process_timeout * 1000,
      success: this.#ajaxSuccess.bind(this),
      error: this.#ajaxError.bind(this),
      complete: this.#release.bind(this),
    });
    // Keep it only if it has not already completed.
    if (active.has(this)) this.request = request;
  }

  abort() {
    if (this.request) {
      const request = this.request;
      this.#release();
      request.abort();
    }
  }

  #release() {
    this.request = null;
    if (active.delete(this)) startQueued();
  }

  #stopObserving() {
    observer?.unobserve(this.element);
    controllers.delete(this.element);
  }

  #resolved() {
    return this.linkA.hasClass('ajax-modified-cls');
  }

  #ajaxSuccess(data) {
    data = data.trim();
    if (typeof data !== 'undefined' && data.length > 0 && data.indexOf('http') !== 0) {
      let cls_name = data;
      let cls_uri = this.clsIdUrlValue;
      const unique_id = this.linkA.attr('href');
      this.linkA.html(cls_name);
      this.linkA.attr('href', cls_uri);
      this.linkA.addClass('ajax-modified-cls');
      //find and process any identical classes (low probability)
      this.#fillIdenticalIds(unique_id, cls_name, cls_uri);
    } else {
      // remove the unique_id separator and the ontology acronym from the href
      this.linkA.attr('href', this.cls_id); // it may not be an ontology class, don't use the cls_uri
      this.linkA.addClass('ajax-modified-cls');
    }
  }

  #ajaxError(xhr, status) {
    if (status === 'abort') return;
    this.linkA.addClass('ajax-error');
  }

  #fillIdenticalIds(unique_id, cls_name, cls_uri) {
    // Only other label-ajax chips: the inserted response contains a link with the same href.
    jQuery('[data-controller~="label-ajax"][href="' + CSS.escape(unique_id) + '"]').each(function () {
      let link = jQuery(this);
      if (!link.hasClass('ajax-modified-cls')) {
        link.html(cls_name);
        link.attr('href', cls_uri);
        link.addClass('ajax-modified-cls');
      }
    });
  }
}
