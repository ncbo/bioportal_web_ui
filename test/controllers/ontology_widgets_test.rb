# frozen_string_literal: true

require 'test_helper'
require 'minitest/mock'
require 'ostruct'

class OntologyWidgetsTest < ActionDispatch::IntegrationTest
  test 'widgets page for an ontology without classes omits the visualization widget' do
    with_ontology(classes: OpenStruct.new(collection: [])) do
      get '/ontologies/LCCCOUNTRYCODES?p=widgets', xhr: true
    end

    assert_response :success
    assert_includes response.body, 'Jump To'
    refute_includes response.body, 'bp_vis_container'
  end

  test 'widgets page shows the visualization for the first class' do
    first_class = OpenStruct.new(id: 'http://example.org/ont/First')

    with_ontology(classes: OpenStruct.new(collection: [first_class])) do
      get '/ontologies/LCCCOUNTRYCODES?p=widgets', xhr: true
    end

    assert_response :success
    assert_includes response.body, CGI.escape(first_class.id)
  end

  private

  def with_ontology(classes:, &block)
    submission = OpenStruct.new(submissionId: 1, submissionStatus: ['RDF'], hasOntologyLanguage: 'OWL')
    explorer = Object.new
    explorer.define_singleton_method(:submissions) { |*| [submission] }
    explorer.define_singleton_method(:latest_submission) { |*| submission }
    explorer.define_singleton_method(:classes) { |*| classes }
    ontology = OpenStruct.new(acronym: 'LCCCOUNTRYCODES', id: 'https://data.example.org/ontologies/LCCCOUNTRYCODES',
                              explore: explorer)
    ontology.define_singleton_method(:flat?) { true }

    LinkedData::Client::Models::Ontology.stub(:find_by_acronym, [ontology], &block)
  end
end
