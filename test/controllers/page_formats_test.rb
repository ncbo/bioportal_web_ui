# frozen_string_literal: true

require 'test_helper'
require 'minitest/mock'
require 'ostruct'

class PageFormatsTest < ActionDispatch::IntegrationTest
  class ApiCalled < StandardError; end

  def without_api(&block)
    raise_api = ->(*) { raise ApiCalled }
    LinkedData::Client::Models::Ontology.stub(:all, raise_api) do
      LinkedData::Client::Models::Ontology.stub(:find_by_acronym, raise_api) do
        LinkedData::Client::Models::Project.stub(:all, raise_api) do
          LinkedData::Client::Models::Project.stub(:get, raise_api, &block)
        end
      end
    end
  end

  %w[/ontologies.json /ontologies/CL.xml /ontologies/CL.txt /ontologies/CL.html /ontologies/CL/concepts.json
     /projects.json /login.xml].each do |path|
    test "#{path} returns 404 without calling the API" do
      without_api { get path }

      assert_response :not_found
    end
  end

  test 'project paths with a suffix are looked up as acronyms, since acronyms may contain dots' do
    requested = nil
    lookup = ->(id, *) { requested = id; OpenStruct.new(errors: ['Not found'], status: 404) }

    LinkedData::Client::Models::Project.stub(:get, lookup) { get '/projects/X.json' }

    assert_response :not_found
    assert_equal 'X.json', requested
  end

  test 'page routes without a suffix still route' do
    assert_recognizes({ controller: 'ontologies', action: 'index' }, '/ontologies')
    assert_recognizes({ controller: 'ontologies', action: 'show', id: 'NCIT' }, '/ontologies/NCIT')
    assert_recognizes({ controller: 'ontologies', action: 'show', acronym: 'NCIT', purl_conceptid: 'C12345' },
                      '/ontologies/NCIT/C12345')
    assert_recognizes({ controller: 'ontologies', action: 'admin', acronym: 'NCIT' }, '/ontologies/NCIT/admin')
    assert_recognizes({ controller: 'concepts', action: 'index', ontology: 'NCIT' }, '/ontologies/NCIT/concepts')
    assert_recognizes({ controller: 'submissions', action: 'edit', ontology_id: 'NCIT', id: '3' },
                      '/ontologies/NCIT/submissions/3/edit')
    assert_recognizes({ controller: 'projects', action: 'show', id: 'Bio.Tools' }, '/projects/Bio.Tools')
    assert_recognizes({ controller: 'login', action: 'index' }, '/login')
  end

  test 'routes that serve other formats keep their suffixes' do
    assert_recognizes({ controller: 'users', action: 'search', format: 'json' }, '/accounts/search.json')
    assert_recognizes({ controller: 'users', action: 'index', format: 'xml' }, '/accounts.xml')
    assert_recognizes({ controller: 'ajax_proxy', action: 'json_ontology', format: 'json' }, '/ajax/json_ontology.json')
    assert_recognizes({ controller: 'login', action: 'login_as', username: 'jane.doe' }, '/login_as/jane.doe')
    assert_recognizes({ controller: 'notes', action: 'virtual_show', ontology: 'NCIT', noteid: 'Note_1.2' },
                      '/ontologies/NCIT/notes/Note_1.2')
    assert_recognizes({ controller: 'robots', action: 'index' }, '/robots.txt')
  end

  test 'ontology pages requested without a suffix still call the API' do
    without_api do
      assert_raises(ApiCalled) { get '/ontologies/NCIT', headers: { 'Accept' => 'text/html' } }
    end
  end
end
