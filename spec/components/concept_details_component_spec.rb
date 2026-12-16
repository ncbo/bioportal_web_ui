# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ConceptDetailsComponent do
  let(:property) { 'http://purl.bioontology.org/ontology/SNOMEDCT/has_finding_site' }
  let(:cache) { ActiveSupport::Cache::MemoryStore.new }
  let(:response_struct) { Struct.new(:label, :errors, keyword_init: true) }
  let(:label_response) { response_struct.new(label: 'Has finding site') }

  before { allow(Rails).to receive(:cache).and_return(cache) }

  def label_for(submission_id)
    described_class.new(id: 'details', acronym: 'SNOMEDCT', submission_id: submission_id)
                   .send(:property_label, 'SNOMEDCT', property)
  end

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
end
