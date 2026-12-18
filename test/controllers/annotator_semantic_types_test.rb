# frozen_string_literal: true

require 'test_helper'
require 'minitest/mock'
require 'ostruct'

class AnnotatorSemanticTypesTest < ActiveSupport::TestCase
  API_ERROR = OpenStruct.new(errors: ['Not found'], status: 404)

  def sty_ontology(classes)
    explorer = Object.new
    explorer.define_singleton_method(:classes) { |*| classes }
    OpenStruct.new(acronym: 'STY', explore: explorer)
  end

  # AnnotatorplusController has the same lookup but can't load without PROXY_URL.
  def semantic_types(sty)
    LinkedData::Client::Models::Ontology.stub(:find_by_acronym, [sty]) do
      AnnotatorController.new.send(:get_semantic_types)
    end
  end

  test 'no semantic types when STY cannot be fetched' do
    assert_equal({}, semantic_types(API_ERROR))
  end

  test 'no semantic types when STY classes cannot be fetched' do
    assert_equal({}, semantic_types(sty_ontology(API_ERROR)))
  end

  test 'STY codes map to labels' do
    page = OpenStruct.new(collection: [OpenStruct.new(id: 'http://purl.bioontology.org/ontology/STY/T047', prefLabel: 'Disease')])

    assert_equal({ 'T047' => 'Disease' }, semantic_types(sty_ontology(page)))
  end
end
