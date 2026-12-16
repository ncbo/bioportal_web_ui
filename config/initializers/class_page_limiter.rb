# frozen_string_literal: true

# Opt-in load shedding for class pages; see lib/middleware/class_page_limiter.rb.
# CLASS_PAGE_MAX_CONCURRENT: class pages one puma worker renders at once (keep it
#   below RAILS_MAX_THREADS so other pages always have a thread).
# REQUEST_MAX_QUEUE_SECONDS: drop GETs that waited longer than this before
#   reaching Rails (needs nginx to send X-Request-Start).
# CLASS_PAGE_RETRY_AFTER: Retry-After seconds sent with the 503.
if ENV['CLASS_PAGE_MAX_CONCURRENT'].present? || ENV['REQUEST_MAX_QUEUE_SECONDS'].present?
  require Rails.root.join('lib/middleware/class_page_limiter').to_s

  Rails.application.config.middleware.insert_before 0, ClassPageLimiter,
                                                    max_concurrent: ENV.fetch('CLASS_PAGE_MAX_CONCURRENT', 0),
                                                    retry_after: ENV.fetch('CLASS_PAGE_RETRY_AFTER', 30),
                                                    max_queue_seconds: ENV['REQUEST_MAX_QUEUE_SECONDS']
end
