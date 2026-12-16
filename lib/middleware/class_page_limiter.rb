# frozen_string_literal: true

# Sheds class-page load before it piles up behind puma.
#
# Class pages are the most expensive pages in the UI.
# Under a crawler burst they used to queue in puma's socket backlog until nginx
# gave up (502 when the backlog overflowed, 504 after proxy_read_timeout), while
# puma kept rendering pages nobody was waiting for. This middleware:
#
# * caps how many class pages one worker renders at once; extra requests get an
#   immediate 503 with Retry-After instead of waiting, so the other threads stay
#   free for the rest of the site. The class tree frame (/ajax/classes/treeview)
#   is deliberately not capped: crawlers don't load it, and capping it would
#   break the tree for people first;
# * drops any GET/HEAD request that already waited longer than max_queue_seconds
#   before reaching the app, using the X-Request-Start header (nginx:
#   `proxy_set_header X-Request-Start "t=${msec}";`). Without the header this
#   check does nothing.
#
# Counters are per process; under puma cluster mode each worker has its own.
class ClassPageLimiter
  CLASS_PAGE = %r{\A/ontologies/[^/]+/?\z}
  # Ignore X-Request-Start values this far off (bad clock or bogus header).
  MAX_PLAUSIBLE_QUEUE_SECONDS = 3600

  def initialize(app, max_concurrent:, retry_after: 30, max_queue_seconds: nil)
    @app = app
    @max_concurrent = max_concurrent.to_i
    @retry_after = retry_after.to_i
    @max_queue_seconds = max_queue_seconds&.to_f
    @in_flight = 0
    @mutex = Mutex.new
  end

  def call(env)
    return shed(env, 'queue') if queued_too_long?(env)
    return @app.call(env) unless @max_concurrent.positive? && heavy?(env)
    return shed(env, 'busy') unless acquire

    begin
      @app.call(env)
    ensure
      release
    end
  end

  private

  def heavy?(env)
    return false unless CLASS_PAGE.match?(env['PATH_INFO'].to_s)

    query = env['QUERY_STRING'].to_s
    query.include?('p=classes') || query.include?('conceptid=')
  end

  def acquire
    @mutex.synchronize do
      return false if @in_flight >= @max_concurrent

      @in_flight += 1
      true
    end
  end

  def release
    @mutex.synchronize { @in_flight -= 1 }
  end

  def queued_too_long?(env)
    return false unless @max_queue_seconds&.positive?
    return false unless %w[GET HEAD].include?(env['REQUEST_METHOD'])

    started = request_start(env['HTTP_X_REQUEST_START'])
    return false unless started

    waited = Time.now.to_f - started
    waited > @max_queue_seconds && waited < MAX_PLAUSIBLE_QUEUE_SECONDS
  end

  # Accepts "t=1700000000.123" (seconds, nginx ${msec}) and integer
  # milliseconds or microseconds, as New Relic does.
  def request_start(header)
    return nil if header.nil? || header.empty?

    value = header.delete_prefix('t=').to_f
    return nil unless value.positive?

    value /= 1_000_000 if value > 1e14
    value /= 1_000 if value > 1e11
    value
  end

  def shed(env, reason)
    body = env['REQUEST_METHOD'] == 'HEAD' ? [] : [<<~HTML]
      <!DOCTYPE html><html><head><title>Busy</title></head>
      <body><h1>BioPortal is busy</h1><p>Please try again in a moment.</p></body></html>
    HTML
    [503,
     { 'content-type' => 'text/html; charset=utf-8',
       'retry-after' => @retry_after.to_s,
       'cache-control' => 'no-store',
       'x-shed-reason' => reason },
     body]
  end
end
