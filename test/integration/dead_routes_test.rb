# frozen_string_literal: true

require 'test_helper'

class DeadRoutesTest < ActionDispatch::IntegrationTest
  %w[/help /ontologies/STY/instances/show].each do |path|
    test "#{path} returns 404" do
      get path
      assert_response :not_found
    end
  end

  # With the dead route gone, this falls through to the legacy
  # /ontologies/:acronym/:purl_conceptid class redirect like any other segment.
  test '/ontologies/STY/instances no longer routes to a missing controller' do
    get '/ontologies/STY/instances'
    assert_redirected_to '/ontologies/STY?p=classes&conceptid=instances'
  end
end
