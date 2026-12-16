# frozen_string_literal: true

require 'spec_helper'
require 'rack/mock'
require_relative '../../lib/middleware/class_page_limiter'

RSpec.describe ClassPageLimiter do
  let(:class_url) { '/ontologies/SNOMEDCT?p=classes&conceptid=http%3A%2F%2Fexample.org%2F1' }

  # An app that blocks until released, so requests stay in flight.
  let(:gate) { Queue.new }
  let(:slow_app) do
    lambda do |_env|
      gate.pop
      [200, {}, ['ok']]
    end
  end

  def get(app, url, headers = {})
    Rack::MockRequest.new(app).get(url, headers)
  end

  it 'sheds class pages over the concurrency cap with a 503 and Retry-After' do
    limiter = described_class.new(slow_app, max_concurrent: 1, retry_after: 15)
    first = Thread.new { get(limiter, class_url) }
    sleep 0.05 until limiter.instance_variable_get(:@in_flight) == 1

    shed = get(limiter, class_url)
    expect(shed.status).to eq(503)
    expect(shed.headers['retry-after']).to eq('15')
    expect(shed.headers['cache-control']).to eq('no-store')

    gate << :go
    expect(first.value.status).to eq(200)
    expect(limiter.instance_variable_get(:@in_flight)).to eq(0)
  end

  it 'does not cap other pages' do
    limiter = described_class.new(slow_app, max_concurrent: 1)
    first = Thread.new { get(limiter, class_url) }
    sleep 0.05 until limiter.instance_variable_get(:@in_flight) == 1

    other = Thread.new { get(limiter, '/ontologies/SNOMEDCT?p=summary') }
    gate << :go
    gate << :go
    expect(other.value.status).to eq(200)
    expect(first.value.status).to eq(200)
  end

  it 'does not cap the tree frame' do
    limiter = described_class.new(slow_app, max_concurrent: 1)
    first = Thread.new { get(limiter, class_url) }
    sleep 0.05 until limiter.instance_variable_get(:@in_flight) == 1
    tree = Thread.new { get(limiter, '/ajax/classes/treeview?ontology=SNOMEDCT') }
    gate << :go
    gate << :go
    expect(tree.value.status).to eq(200)
    first.join
  end

  it 'releases the slot when the app raises' do
    limiter = described_class.new(->(_env) { raise 'boom' }, max_concurrent: 1)
    expect { get(limiter, class_url) }.to raise_error('boom')
    expect(limiter.instance_variable_get(:@in_flight)).to eq(0)
  end

  describe 'queue time' do
    let(:fast_app) { ->(_env) { [200, {}, ['ok']] } }
    let(:limiter) { described_class.new(fast_app, max_concurrent: 0, max_queue_seconds: 10) }

    it 'drops GETs that waited longer than max_queue_seconds' do
      res = get(limiter, '/', 'HTTP_X_REQUEST_START' => "t=#{format('%.3f', Time.now.to_f - 30)}")
      expect(res.status).to eq(503)
      expect(res.headers['x-shed-reason']).to eq('queue')
    end

    it 'accepts microsecond timestamps' do
      res = get(limiter, '/', 'HTTP_X_REQUEST_START' => "t=#{((Time.now.to_f - 30) * 1_000_000).to_i}")
      expect(res.status).to eq(503)
    end

    it 'ignores implausible timestamps' do
      expect(get(limiter, '/', 'HTTP_X_REQUEST_START' => 't=1000').status).to eq(200)
      expect(get(limiter, '/', 'HTTP_X_REQUEST_START' => "t=#{Time.now.to_f + 60}").status).to eq(200)
    end

    it 'passes fresh requests, requests without the header, and POSTs' do
      expect(get(limiter, '/', 'HTTP_X_REQUEST_START' => "t=#{Time.now.to_f}").status).to eq(200)
      expect(get(limiter, '/').status).to eq(200)
      post = Rack::MockRequest.new(limiter).post('/', 'HTTP_X_REQUEST_START' => "t=#{Time.now.to_f - 30}")
      expect(post.status).to eq(200)
    end
  end
end
