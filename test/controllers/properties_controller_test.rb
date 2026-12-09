# frozen_string_literal: true

require 'test_helper'

# Exercises the Properties tab against the live API configured in $REST_URL.
# Override the ontology with PROPERTIES_ONTOLOGY; tests skip if it has no properties.
class PropertiesControllerTest < ActionDispatch::IntegrationTest
  ACRONYM = ENV.fetch('PROPERTIES_ONTOLOGY', 'BRO')

  setup do
    roots = LinkedData::Client::HTTP.get("/ontologies/#{ACRONYM}/properties/roots")
    skip "#{ACRONYM} has no properties" unless roots.is_a?(Array) && roots.any?
    @property_id = roots.first.id
  end

  test 'ontology page renders the properties section' do
    get ontology_path(ACRONYM, p: 'properties')
    assert_response :success
    assert_select 'turbo-frame#properties'
    assert_select 'turbo-frame#properties_sorted_list_view-page-1'
    assert_select 'turbo-frame#property_show'
  end

  test 'index renders the property tree' do
    get "/ontologies/#{ACRONYM}/properties", headers: { 'Turbo-Frame' => 'properties_sorted_list_view-page-1' }
    assert_response :success
    assert_includes response.body, @property_id
  end

  test 'show redirects to the ontology page outside a turbo frame' do
    get "/ontologies/#{ACRONYM}/properties/show", params: { id: @property_id }
    assert_response :redirect
    location = URI.parse(response.location)
    query = Rack::Utils.parse_query(location.query)
    assert_equal "/ontologies/#{ACRONYM}", location.path
    assert_equal 'properties', query['p']
    assert_equal @property_id, query['propertyid']
  end

  test 'show renders property details inside a turbo frame' do
    get "/ontologies/#{ACRONYM}/properties/show", params: { id: @property_id },
                                                  headers: { 'Turbo-Frame' => 'property_show' }
    assert_response :success
    assert_select 'turbo-frame#property_show'
  end

  test 'show_children returns turbo streams' do
    get '/ajax/properties/children', params: { ontology: ACRONYM, propertyid: @property_id },
                                     headers: { 'Accept' => 'text/vnd.turbo-stream.html' }
    assert_response :success
    assert_includes response.media_type, 'turbo-stream'
  end
end
