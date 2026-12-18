# frozen_string_literal: true

require 'test_helper'
require 'minitest/mock'

class PathFormatTest < ActionDispatch::IntegrationTest
  class ApiCalled < StandardError; end

  class MissingTemplateProbeController < ApplicationController
    def show
      render 'path_format_test/does_not_exist'
    end
  end

  def without_api(&block)
    LinkedData::Client::Models::Ontology.stub(:all, ->(*) { raise ApiCalled }) do
      LinkedData::Client::Models::Ontology.stub(:find_by_acronym, ->(*) { raise ApiCalled }, &block)
    end
  end

  %w[/ontologies.json /ontologies/CL.xml /ontologies/CL.txt /login.xml].each do |path|
    test "#{path} returns 404 without calling the API" do
      without_api { get path }

      assert_response :not_found
    end
  end

  test 'an HTML-only page requested as JSON via Accept returns 404' do
    get '/login', headers: { 'Accept' => 'application/json' }

    assert_response :not_found
  end

  test 'HTML pages still render' do
    get '/login', headers: { 'Accept' => 'text/html' }

    assert_response :success
  end

  test 'robots.txt still renders' do
    File.stub(:read, "User-agent: *\n") { get '/robots.txt' }

    assert_response :success
  end

  test 'a missing HTML template is still a server error' do
    with_routing do |set|
      set.draw { get '/probe', to: 'path_format_test/missing_template_probe#show' }

      assert_raises(ActionView::MissingTemplate) do
        get '/probe', headers: { 'Accept' => 'text/html' }
      end
    end
  end
end
