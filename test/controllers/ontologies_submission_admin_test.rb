# frozen_string_literal: true

require 'test_helper'
require 'minitest/mock'
require 'ostruct'

# The ontology-administration endpoints under /ontologies/:acronym proxy
# privileged calls to the REST API using the portal's own API key, so an
# unauthenticated caller reaching them acts with the portal service account's
# rights. Every one of them must require an ontology administrator session.
class OntologiesSubmissionAdminTest < ActionDispatch::IntegrationTest
  ACRONYM = 'TESTONT'
  ADMIN_URI = 'http://test.local/users/ontadmin'

  # Records every call so a test can assert the API was never reached.
  def recording_http
    calls = []
    recorder = lambda do |path, *_rest|
      calls << path
      OpenStruct.new(process_id: 'proc-1')
    end
    [calls, recorder]
  end

  def with_ontology(administered_by: [ADMIN_URI], &block)
    with_stubbed_ontology(ACRONYM, administered_by: administered_by, &block)
  end

  # --- anonymous callers -------------------------------------------------

  test 'DELETE submissions is refused for an anonymous visitor' do
    calls, recorder = recording_http

    with_ontology do
      LinkedData::Client::HTTP.stub(:delete, recorder) do
        delete submissions_ontology_path(ACRONYM), params: { ontology_submission_ids: %w[1 2] }
      end
    end

    assert_redirected_to '/'
    assert_empty calls, 'must not issue the delete to the REST API'
  end

  test 'GET submission rows is refused for an anonymous visitor' do
    calls, recorder = recording_http

    with_ontology do
      LinkedData::Client::HTTP.stub(:get, recorder) do
        get submission_rows_ontology_path(ACRONYM)
      end
    end

    assert_redirected_to '/'
    assert_empty calls, 'must not fetch submissions from the REST API'
  end

  test 'GET bulk delete status is refused for an anonymous visitor' do
    calls, recorder = recording_http

    with_ontology do
      LinkedData::Client::HTTP.stub(:get, recorder) do
        get bulk_delete_status_ontology_path(ACRONYM, 'some-process-id')
      end
    end

    assert_redirected_to '/'
    assert_empty calls, 'must not poll the REST API'
  end

  # --- signed-in callers -------------------------------------------------

  test 'DELETE submissions is refused for a user who does not administer the ontology' do
    sign_in_as user_double(id: 'http://test.local/users/someone-else')
    calls, recorder = recording_http

    with_ontology do
      LinkedData::Client::HTTP.stub(:delete, recorder) do
        delete submissions_ontology_path(ACRONYM), params: { ontology_submission_ids: %w[1] }
      end
    end

    assert_redirected_to '/'
    assert_empty calls, 'must not issue the delete to the REST API'
  end

  test 'DELETE submissions is allowed for an ontology administrator' do
    sign_in_as user_double(id: ADMIN_URI)
    calls, recorder = recording_http

    with_ontology do
      LinkedData::Client::HTTP.stub(:delete, recorder) do
        delete submissions_ontology_path(ACRONYM), params: { ontology_submission_ids: %w[1 2] }
      end
    end

    assert_response :success
    assert_equal 'proc-1', JSON.parse(response.body)['process_id']
    assert_equal 1, calls.length, 'should reach the REST API exactly once'
  end

  test 'DELETE submissions is allowed for a site administrator' do
    sign_in_as user_double(id: 'http://test.local/users/siteadmin', admin: true)
    calls, recorder = recording_http

    with_ontology(administered_by: []) do
      LinkedData::Client::HTTP.stub(:delete, recorder) do
        delete submissions_ontology_path(ACRONYM), params: { ontology_submission_ids: %w[1] }
      end
    end

    assert_response :success
    assert_equal 1, calls.length
  end
end
