# frozen_string_literal: true

require 'test_helper'

class HelpRouteTest < ActionDispatch::IntegrationTest
  test '/help is gone and returns 404' do
    get '/help'
    assert_response :not_found
  end
end
