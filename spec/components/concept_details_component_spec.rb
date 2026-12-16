# frozen_string_literal: true

require 'rails_helper'
require 'view_component/test_helpers'

RSpec.describe ConceptDetailsComponent, type: :component do
  include ViewComponent::TestHelpers

  let(:property) { 'http://purl.bioontology.org/ontology/SNOMEDCT/has_finding_site' }
  let(:label_path) { "/ontologies/SNOMEDCT/properties/#{CGI.escape(property)}/label" }
  let(:cache) { ActiveSupport::Cache::MemoryStore.new }
  let(:response_struct) { Struct.new(:label, :errors, keyword_init: true) }
  let(:label_response) { response_struct.new(label: 'Has finding site') }

  before { allow(Rails).to receive(:cache).and_return(cache) }

  def label_for(submission_id)
    described_class.new(id: 'details', acronym: 'SNOMEDCT', submission_id: submission_id)
                   .send(:property_label, property)
  end

  describe 'property label cache' do
    it 'fetches a property label once per submission' do
      expect(LinkedData::Client::HTTP).to receive(:get).once.and_return(label_response)

      2.times { expect(label_for('sub/1')).to eq('Has finding site') }
    end

    it 'fetches the label again for a new submission' do
      expect(LinkedData::Client::HTTP).to receive(:get).twice.and_return(label_response)

      label_for('sub/1')
      label_for('sub/2')
    end

    it 'does not cache an error response' do
      error = response_struct.new(errors: ['Not found'], label: nil)
      expect(LinkedData::Client::HTTP).to receive(:get).twice.and_return(error, label_response)

      expect(label_for('sub/1')).to be_nil
      expect(label_for('sub/1')).to eq('Has finding site')
    end

    it 'does not cache a failed lookup' do
      calls = 0
      allow(LinkedData::Client::HTTP).to receive(:get) do
        calls += 1
        raise Faraday::ConnectionFailed, 'connection refused' if calls == 1

        label_response
      end

      expect(label_for('sub/1')).to be_nil
      expect(label_for('sub/1')).to eq('Has finding site')
      expect(calls).to eq(2)
    end
  end

  describe 'row names' do
    def row_name
      properties = Struct.new(property.to_sym).new(['Finding site value'])
      rendered = render_inline(
        described_class.new(id: 'concept-details', acronym: 'SNOMEDCT', submission_id: 'sub/1',
                            properties: properties, bottom_keys: %w[subClassOf])
      )
      rendered.css('.raw-table th').map { |th| th.text.strip }.first
    end

    it "is the property's label in the ontology" do
      allow(LinkedData::Client::HTTP).to receive(:get).with(label_path).and_return(label_response)

      expect(row_name).to eq('Has finding site')
    end

    it "is the URI's last segment when the ontology has no label for it" do
      allow(LinkedData::Client::HTTP).to receive(:get).with(label_path).and_return(response_struct.new(label: nil))

      expect(row_name).to eq('has_finding_site')
    end

    it "is the URI's last segment when the lookup fails" do
      allow(LinkedData::Client::HTTP).to receive(:get).with(label_path).and_raise(Faraday::TimeoutError)

      expect(row_name).to eq('has_finding_site')
    end
  end
end
