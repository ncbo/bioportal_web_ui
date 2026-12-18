# frozen_string_literal: true

require 'test_helper'
require 'minitest/mock'
require 'ostruct'

class ProjectsShowTest < ActionDispatch::IntegrationTest
  ONT_PREFIX = 'https://data.example.org/ontologies/'

  def project(acronym, used)
    OpenStruct.new(acronym: acronym, name: acronym, creator: [], ontologyUsed: used.map { |a| ONT_PREFIX + a })
  end

  def ontology(acronym, name)
    OpenStruct.new(id: ONT_PREFIX + acronym, acronym: acronym, name: name)
  end

  test 'ontologies the API cannot return are left out of the project page' do
    all = [ontology('ZEBRA', 'Zebra Ontology'), ontology('ANT', 'Ant Ontology'), ontology('OTHER', 'Unused')]
    single = ->(id, *) { all.find { |o| o.id == id } || OpenStruct.new(errors: ['Not found'], status: 404) }

    LinkedData::Client::Models::Project.stub(:get, project('TCA', %w[ZEBRA GONE ANT])) do
      LinkedData::Client::Models::Ontology.stub(:get, single) do
        get '/projects/TCA', headers: { 'Accept' => 'text/html' }
      end
    end

    assert_response :success
    assert_equal ['Ant Ontology', 'Zebra Ontology'], css_select('li a').map(&:text).grep(/Ontology/)
    refute_includes response.body, 'Unused'
  end

  test 'project acronyms with spaces are escaped for the API' do
    requested = nil
    lookup = ->(id, *) { requested = id; project('DECIDE_EU 2020', []) }

    LinkedData::Client::Models::Project.stub(:get, lookup) do
      get '/projects/DECIDE_EU%202020', headers: { 'Accept' => 'text/html' }
    end

    assert_response :success
    assert_equal 'DECIDE_EU+2020', requested
  end

  [400, 404].each do |status|
    test "projects the API answers with #{status} return 404" do
      LinkedData::Client::Models::Project.stub(:get, OpenStruct.new(errors: ['Not found'], status: status)) do
        get '/projects/NOPE', headers: { 'Accept' => 'text/html' }
      end

      assert_response :not_found
    end
  end
end
