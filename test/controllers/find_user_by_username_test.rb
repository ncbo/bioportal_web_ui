# frozen_string_literal: true

require 'test_helper'
require 'minitest/mock'

class FindUserByUsernameTest < ActiveSupport::TestCase
  setup { @controller = ApplicationController.new }

  def lookup(name, response)
    requested = nil
    get = proc do |id, params = {}|
      requested = [id, params]
      response
    end
    result = LinkedData::Client::Models::User.stub(:get, get) do
      @controller.send(:find_user_by_username, name)
    end
    [result, requested]
  end

  test 'fetches the account directly by escaped username' do
    user = OpenStruct.new(username: 'jane doe')
    result, requested = lookup('jane doe', user)
    assert_same user, result
    assert_equal 'jane+doe', requested.first
    assert_equal LinkedData::Client::Models::User.attributes, requested.last[:include]
  end

  test 'returns nil when the account does not exist' do
    result, = lookup('nobody', OpenStruct.new(status: 404, errors: ['not found']))
    assert_nil result
  end

  test 'returns nil for a blank username without calling the API' do
    result, requested = lookup('', OpenStruct.new(username: 'x'))
    assert_nil result
    assert_nil requested
  end
end
