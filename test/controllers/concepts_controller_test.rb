# frozen_string_literal: true

require 'test_helper'
require 'minitest/mock'

class ConceptsControllerTest < ActionDispatch::IntegrationTest
  test 'the tree frame returns 404 for an unknown ontology' do
    LinkedData::Client::Models::Ontology.stub(:find_by_acronym, []) do
      get '/ajax/classes/treeview', params: { ontology: 'BOGUS' }
    end

    assert_response :not_found
  end
end
