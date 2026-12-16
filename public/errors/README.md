# Upstream error pages

Static pages for nginx to serve when the Rails app (puma) can't answer, in place of nginx's bare "502 Bad Gateway". There is one design with a different line per status:

- `502.html`: puma is down or its socket backlog is full
- `503.html`: nginx itself rejects the request, for example with `limit_req`
- `504.html`: puma didn't answer within `proxy_read_timeout`

The pages are self-contained: inline CSS, the logo as a data URI, no JavaScript and no requests back to the app, which is down when they are shown. They aren't Rails' error pages; the app's 403/404/500 still come from `ErrorsController` (`config.exceptions_app`). Because they sit in `public/`, they can be fetched directly at `/errors/502.html` unless nginx has the `internal` location below.

## nginx

Add this to the app's `server` block, next to the location that proxies to puma. Set `root` to the deployed app's `public/` directory:

```nginx
error_page  502 =503 /errors/502.html;
error_page  503      /errors/503.html;
error_page  504 =503 /errors/504.html;

location ^~ /errors/ {
  internal;                      # only reachable through error_page; direct requests get 404
  root /opt/ontoportal/bioportal_web_ui/current/public;
  add_header Retry-After 60 always;
  add_header Cache-Control no-store always;
}
```

Notes:

- **Deploy order.** Deploy a release that contains `public/errors/` before adding this config. If `error_page` points at a file that is missing, for example after a rollback to an older release, nginx serves a 404 instead.
- **Headers.** An `add_header` inside a location stops server-level `add_header` directives, such as HSTS, from being inherited there. Repeat any you need in this location.

`proxy_intercept_errors` can stay off, which is the default. The 502s and 504s that nginx generates itself are caught without it. Responses from the app pass through unchanged, including any 503 it sends with its own `Retry-After`.

## Why everything is sent as 503

Behind Cloudflare, an origin 502 or 504 is replaced by Cloudflare's own "Bad gateway" page. An origin 503 is passed through. 503 with `Retry-After` is also the status crawlers treat as "back off and retry later". The access log will therefore show 503 where it used to show 502 or 504. The error log still records each upstream failure, and adding `$upstream_status` to the `log_format` keeps the original status in the access log.

## Adapting for another portal

Edit the three files the same way. Change:

- the portal name
- the support email
- the help and API links
- the logo data URI (the `<img>` in `<header>`)
- the colours in `:root`

The BioPortal logo is `app/assets/images/logos/bioportal-logo.png`, base64-encoded.
