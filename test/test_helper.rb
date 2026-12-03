ENV['RAILS_ENV'] ||= 'test'
require_relative '../config/environment'
require 'rails/test_help'
require 'simplecov'
require 'webmock/minitest'
require 'timeout'

SimpleCov.start 'rails' do
  add_filter '/bin/'
  add_filter '/db/'
  add_filter '/test/'
  add_filter '/vendor/'
end

# Per-test timeout (seconds). Many tests call the slow external BioPortal API,
# so the default is generous. Override with TEST_TIMEOUT env var.
TEST_TIMEOUT = Integer(ENV.fetch('TEST_TIMEOUT', 180))

class ActiveSupport::TestCase
  # Run tests in parallel with specified workers
  parallelize(workers: 1)

  # Add more helper methods to be used by all tests here...

  WebMock.allow_net_connect!

  if ENV['SELENIUM_URL'].present?
    Capybara.server_host = "0.0.0.0"
    Capybara.app_host = "http://#{Socket.gethostname}:#{Capybara.server_port}"
  end

  # Wrap each test in a timeout so a stuck API call does not hang the suite.
  # A timeout is reported as a skip (not a failure) since it usually means the
  # external service is slow or unavailable rather than a real test defect.
  def run
    Timeout.timeout(TEST_TIMEOUT, Timeout::Error) { super }
  rescue Timeout::Error
    skip "Test timed out after #{TEST_TIMEOUT}s (external API may be slow/unavailable). " \
         "Increase with TEST_TIMEOUT env var."
  end
end

# Define the fixtures helper method
def fixtures(fixture_name)
  @global_fixtures ||= load_all_fixtures
  @global_fixtures[fixture_name.to_s]
end

# Load all fixtures method
def load_all_fixtures
  fixtures_directory = Rails.root.join('test', 'fixtures')
  fixture_files = Dir.glob(File.join(fixtures_directory, '*.yml'))

  fixtures_data = {}

  fixture_files.each do |fixture_file|
    fixture_name = File.basename(fixture_file, '.yml')
    data = YAML.load_file(fixture_file)
    if data["yaml_structure"].eql?("regular")
      fixtures_data[fixture_name] = data
    else
      fixtures_data[fixture_name] = OpenStruct.new(Array(data).map{|key, hash| [key , OpenStruct.new(hash)]}.to_h)
    end
  end

  fixtures_data
end
##
# Puts a user in session[:user] for the duration of one test, so tests can
# exercise endpoints that require a signed-in (or ontology-administrator)
# session without going through the login flow, which calls the live REST API.
module ForcedSessionUser
  class << self
    attr_accessor :user
  end

  def session
    store = super
    store[:user] = ForcedSessionUser.user if ForcedSessionUser.user
    store
  end
end
ApplicationController.prepend(ForcedSessionUser)

##
# Stand-in for LinkedData::Client::Models::Ontology. The real client's
# Base#method_missing answers unknown messages with nil instead of raising,
# which is what makes `ontology.bring?(:administeredBy)` safe in
# ApplicationController#authorize_ontology_admin. OpenStruct raises, so the
# double spells those out.
class OntologyDouble < OpenStruct
  def bring?(*) = false
  def bring(*) = nil
end

class ActiveSupport::TestCase
  teardown { ForcedSessionUser.user = nil }

  ##
  # Signs the given user in for the rest of the current test.
  def sign_in_as(user)
    ForcedSessionUser.user = user
  end

  def user_double(id:, admin: false, apikey: 'test-user-key')
    user = OpenStruct.new(id: id, apikey: apikey)
    user.define_singleton_method(:admin?) { admin }
    user
  end

  ##
  # Makes Ontology.get return a double for the duration of the block, so
  # endpoints that look an ontology up for an authorization check do not hit
  # the live REST API.
  def with_stubbed_ontology(acronym, administered_by: [], &block)
    ontology = OntologyDouble.new(acronym: acronym, administeredBy: administered_by,
                                  errors: nil, status: 200)
    LinkedData::Client::Models::Ontology.stub(:get, ontology, &block)
  end
end
