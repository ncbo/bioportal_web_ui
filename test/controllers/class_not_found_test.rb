# frozen_string_literal: true

require 'test_helper'
require 'minitest/mock'
require 'ostruct'

class ClassNotFoundTest < ActionDispatch::IntegrationTest
  INVALID_IRI = OpenStruct.new(errors: ["The input class id 'J3370' is not a valid IRI"], status: 400)
  NOT_FOUND = OpenStruct.new(errors: ['Resource not found'], status: 404)

  [true, false].each do |flat|
    test "class page for a class the API rejects returns 404 (flat: #{flat})" do
      with_ontology(flat: flat, single_class: INVALID_IRI) do
        get '/ontologies/HCPCS?p=classes&conceptid=J3370&lang=en', headers: { 'Accept' => 'text/html' }
      end

      assert_response :not_found
    end
  end

  test 'class details frame for a missing class returns 404' do
    with_ontology(flat: false, single_class: NOT_FOUND) do
      get '/ontologies/HCPCS/concepts/show?id=J3370&lang=en', headers: { 'Turbo-Frame' => 'concept_show', 'Accept' => 'text/html' }
    end

    assert_response :not_found
  end

  test 'class details frame for an unknown ontology returns 404' do
    LinkedData::Client::Models::Ontology.stub(:find_by_acronym, [NOT_FOUND]) do
      get '/ontologies/NOPE/concepts/show?id=X&lang=en', headers: { 'Turbo-Frame' => 'concept_show', 'Accept' => 'text/html' }
    end

    assert_response :not_found
  end

  test 'class details frame for a private ontology returns 403' do
    LinkedData::Client::Models::Ontology.stub(:find_by_acronym, [OpenStruct.new(errors: ['Access denied'], status: 403)]) do
      get '/ontologies/PRIVATE/concepts/show?id=X&lang=en', headers: { 'Turbo-Frame' => 'concept_show', 'Accept' => 'text/html' }
    end

    assert_response :forbidden
  end

  test 'entity graph for a missing class returns 404' do
    with_ontology(flat: false, single_class: NOT_FOUND) do
      get '/ajax/entity_graph?ontologyid=HCPCS&conceptid=J3370', headers: { 'Accept' => 'text/html' }
    end

    assert_response :not_found
  end

  test 'date-sorted class list returns 404 when the API rejects the page' do
    with_ontology(flat: false, single_class: nil, classes: OpenStruct.new(errors: ['page must be an integer'], status: 400)) do
      get '/ajax/classes/date_sorted_list?ontology=HCPCS&page=abc&lang=en', headers: { 'Accept' => 'text/html' }
    end

    assert_response :not_found
  end

  test 'date-sorted class list for an unknown ontology returns 404' do
    LinkedData::Client::Models::Ontology.stub(:find_by_acronym, [NOT_FOUND]) do
      get '/ajax/classes/date_sorted_list?ontology=NOPE&page=1', headers: { 'Accept' => 'text/html' }
    end

    assert_response :not_found
  end

  test 'class details without an ontology returns 404' do
    get '/ajax/class_details?conceptid=X', headers: { 'Accept' => 'text/html' }

    assert_response :not_found
  end

  test 'class details without a class id returns 400' do
    get '/ajax/class_details?ontology=HCPCS', headers: { 'Accept' => 'text/html' }

    assert_response :bad_request
  end

  private

  def with_ontology(flat:, single_class:, classes: nil, &block)
    submission = OpenStruct.new(submissionId: 1, submissionStatus: ['RDF'], hasOntologyLanguage: 'OWL')
    explorer = Object.new
    explorer.define_singleton_method(:submissions) { |*| [submission] }
    explorer.define_singleton_method(:latest_submission) { |*| submission }
    explorer.define_singleton_method(:single_class) { |*| single_class }
    explorer.define_singleton_method(:classes) { |*| classes }
    ontology = OpenStruct.new(acronym: 'HCPCS', id: 'https://data.example.org/ontologies/HCPCS', explore: explorer)
    ontology.define_singleton_method(:flat?) { flat }

    LinkedData::Client::Models::Ontology.stub(:find_by_acronym, [ontology], &block)
  end
end
