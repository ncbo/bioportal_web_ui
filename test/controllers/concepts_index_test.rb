# frozen_string_literal: true

require 'test_helper'
require 'minitest/mock'

class ConceptsIndexTest < ActionDispatch::IntegrationTest
  OLD_TREE_LINK = '/ontologies/NCIT/concepts/?id=http%3A%2F%2Fncicb.nci.nih.gov%2Fxml%2Fowl%2FEVS%2FThesaurus.owl%23C156421&lang=en'
  TREE_FRAME = { 'Turbo-Frame' => 'C156421_childs', 'Accept' => 'text/html' }.freeze

  class ApiCalled < StandardError; end

  def without_api(&block)
    LinkedData::Client::Models::Ontology.stub(:explore, ->(*) { raise ApiCalled }, &block)
  end

  test 'old class links without concept_schemes return 404 without calling the API' do
    without_api { get OLD_TREE_LINK, headers: { 'Accept' => 'text/html' } }

    assert_response :not_found
  end

  test 'requests outside the tree return 404 without calling the API' do
    without_api { get "#{OLD_TREE_LINK}&concept_schemes=", headers: { 'Accept' => 'text/html' } }

    assert_response :not_found
  end

  test 'array-valued concept_schemes outside the tree return 404' do
    without_api { get "#{OLD_TREE_LINK}&concept_schemes[]=a", headers: { 'Accept' => 'text/html' } }

    assert_response :not_found
  end

  test 'tree requests without a concept id return 400' do
    without_api { get '/ontologies/NCIT/concepts?concept_schemes=', headers: TREE_FRAME }

    assert_response :bad_request
  end

  test 'tree requests load children' do
    without_api do
      assert_raises(ApiCalled) { get "#{OLD_TREE_LINK}&concept_schemes=", headers: TREE_FRAME }
    end
  end
end
