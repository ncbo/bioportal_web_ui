# frozen_string_literal: true

require 'test_helper'
require 'minitest/mock'

class ConceptsIndexTest < ActionDispatch::IntegrationTest
  OLD_TREE_LINK = '/ontologies/NCIT/concepts/?id=http%3A%2F%2Fncicb.nci.nih.gov%2Fxml%2Fowl%2FEVS%2FThesaurus.owl%23C156421&lang=en'

  class ApiCalled < StandardError; end

  test 'old class links without concept_schemes return 404 without calling the API' do
    LinkedData::Client::Models::Ontology.stub(:explore, ->(*) { raise ApiCalled }) do
      get OLD_TREE_LINK, headers: { 'Accept' => 'text/html' }
    end

    assert_response :not_found
  end

  test 'requests without a concept id return 404' do
    get '/ontologies/NCIT/concepts', headers: { 'Accept' => 'text/html' }

    assert_response :not_found
  end

  test 'array-valued concept_schemes returns 404' do
    LinkedData::Client::Models::Ontology.stub(:explore, ->(*) { raise ApiCalled }) do
      get "#{OLD_TREE_LINK}&concept_schemes[]=a", headers: { 'Accept' => 'text/html' }
    end

    assert_response :not_found
  end

  test 'tree requests with concept_schemes still load children' do
    LinkedData::Client::Models::Ontology.stub(:explore, ->(*) { raise ApiCalled }) do
      assert_raises(ApiCalled) do
        get "#{OLD_TREE_LINK}&concept_schemes=", headers: { 'Accept' => 'text/vnd.turbo-stream.html' }
      end
    end
  end
end
