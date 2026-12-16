# frozen_string_literal: true

class ConceptDetailsComponent < ViewComponent::Base
  include ApplicationHelper
  include OntologiesHelper
  include MultiLanguagesHelper

  # How long a property's label is cached. The API's /properties/:id/label
  # response has no Last-Modified header, so the API client never caches it, and
  # a class page would otherwise make one API call per property row. The cache
  # key includes the submission, so a new submission's labels are fetched fresh.
  PROPERTY_LABEL_TTL = 1.day

  renders_one :header, TableComponent
  renders_many :sections, TableRowComponent

  attr_reader :concept_properties

  def initialize(id:, acronym:, concept_id: nil, properties: nil, top_keys: [], bottom_keys: [], exclude_keys: [],
                 submission_id: nil)
    @acronym = acronym
    @submission_id = submission_id
    @properties = properties
    @top_keys = top_keys
    @bottom_keys = bottom_keys
    @exclude_keys = exclude_keys
    @id = id
    @concept_id = concept_id

    @concept_properties = concept_properties2hash(@properties, acronym) if @properties
  end

  def add_sections(keys, &block)
    scheme_set = properties_set_by_keys(keys,concept_properties)
    rows = row_hash_properties(scheme_set, concept_properties, &block)

    rows.each do |row|
      with_section do |table_row|
        table_row.create(*row)
      end
    end

  end

  def row_hash_properties(properties_set, ontology_acronym, &block)
    out = []
    properties_set&.each do |key, data|
      next if exclude_relation?(key) || !data[:values]

      values = data[:values]
      url = data[:key]
      style_as_badge = values.is_a?(Array) && values.size > 1 && short_values(values)

      ajax_links = Array(values).map do |v|
        if block_given?
          capture(v, &block)
        else
          if v.is_a?(String)
            get_link_for_cls_ajax(v, ontology_acronym, '_blank', style_as_badge)
          else
            display_in_multiple_languages([v].to_h, style_as_badge: true)
          end
        end
      end

      out << [
        { th: content_tag(:span, remove_owl_notation(key), title: url, 'data-controller': 'tooltip') },
        { td: list_items_component(max_items: 5) { |r| ajax_links.map { |val| r.with_container { val.html_safe } } } }
      ]
    end
    out
  end

  def short_values(vals)
    vals.each do |str|
      word_count = str.split.count
      character_count = str.length

      unless word_count < 10 && character_count < 100
        return false
      end
    end
    true
  end

  def properties_set_by_keys(keys, concept_properties, exclude_keys = [])
    concept_properties&.select do |k, v|
      (keys.include?(k) || !keys.select { |key| v[:key].to_s.include?(key) }.empty?) && !exclude_keys.include?(k) &&
        exclude_keys.select { |key| v[:key].to_s.include?(key) }.empty?
    end
  end

  def filter_properties(top_keys, bottom_keys, exclude_keys, concept_properties)
    all_keys = concept_properties&.keys || []
    top_set = properties_set_by_keys(top_keys, concept_properties, exclude_keys)
    bottom_set = properties_set_by_keys(bottom_keys, concept_properties, exclude_keys)
    leftover = properties_set_by_keys(all_keys, concept_properties, exclude_keys)
    leftover = leftover&.reject { |key, _| top_set.key?(key) || bottom_set.key?(key) }
    [top_set, leftover, bottom_set]
  end

  private



  def concept_properties2hash(properties, ontology_acronym)
    # NOTE: example properties
    #
    # properties
    #=> #<struct
    #  http://www.w3.org/2000/01/rdf-schema#label=
    #    [#<struct
    #      object="Etiological thing",
    #      string="Etiological thing",
    #      links=nil,
    #      context=nil>],
    #  http://stagedata.bioontology.org/metadata/def/prefLabel=
    #    [#<struct
    #      object="Etiological thing",
    #      string="Etiological thing",
    #      datatype="http://www.w3.org/2001/XMLSchema#string",
    #      links=nil,
    #      context=nil>],
    #  http://www.w3.org/2000/01/rdf-schema#comment=
    #    [#<struct  object="AD444", string="AD444", links=nil, context=nil>],
    #  http://scai.fraunhofer.de/NDDUO#Synonym=
    #    [#<struct  object="Etiology", string="Etiology", links=nil, context=nil>],
    #  http://www.w3.org/2000/01/rdf-schema#subClassOf=
    #    ["http://www.w3.org/2002/07/owl#Thing"],
    #  http://www.w3.org/1999/02/22-rdf-syntax-ns#type=
    #    ["http://www.w3.org/2002/07/owl#Class"],
    #  links=nil,
    #  context=nil>
    properties_data = {}
    keys = properties.members # keys is an array of symbols
    keys.each do |key|
      next if properties[key].nil? # ignore :context and :links when nil.

      # Shorten the key into a simple label
      k = key.to_s if key.kind_of?(Symbol)
      k ||= key
      label = key
      if k.to_s.start_with?("http")
        label = property_label(k)
        if label.nil? || label.empty?
          k = k.gsub(/.*#/, '') # greedy regex replace everything up to last '#'
          k = k.gsub(/.*\//, '') # greedy regex replace everything up to last '/'
          # That might take care of nearly everything to be shortened.
          label = k
        end
      end
      begin
        # Try to simplify the property values, when they are a struct.
        if properties[key].is_a?(OpenStruct)
          values = language_hash(properties[key])
        else
          values = properties[key].map { |v| v.string }
        end
      rescue
        # Each value is probably a simple datatype already.
        values = properties[key]
      end
      data = { :key => key, :values => values }
      properties_data[label] = data
    end
    properties_data
  end

  # Nil when the lookup fails, so the row falls back to the URI's last segment
  # instead of failing the page. Error responses and failures are not cached
  # (nil + skip_nil); a property with no label is cached as "".
  def property_label(uri)
    key = ['property_label', @acronym, @submission_id, uri]
    Rails.cache.fetch(key, expires_in: PROPERTY_LABEL_TTL, skip_nil: true) do
      response = LinkedData::Client::HTTP.get("/ontologies/#{@acronym}/properties/#{CGI.escape(uri)}/label")
      next nil if response.respond_to?(:errors) && response.errors.present?

      response.label || ''
    end
  rescue StandardError => e
    Rails.logger.warn("Property label lookup failed for #{uri} in #{@acronym}: #{e.message.lines.first&.strip}")
    nil
  end

  def exclude_relation?(relation_to_check, ontology = nil)
    excluded_relations = ["type", "rdf:type", "[R]", "SuperClass", "InstanceCount"]

    excluded_relations.each do |relation|
      return true if relation_to_check.is_a?(Array) && relation_to_check.include?(relation)
    end
    return false
  end

  def remove_owl_notation(string)
    # TODO_REV: No OWL notation, but should we modify the IRI?
    return string

    unless string.nil?
      strings = string.split(":")
      if strings.size < 2
        # return string.titleize
        return string
      else
        # return strings[1].titleize
        return strings[1]
      end
    end
  end

  def convert_dates(hash)
    hash&.transform_values do |property|
      if property[:key].to_s.include?("modified") || property[:key].to_s.include?("created")
        value = property[:values].first
        parsed_date = l(Date.parse(value), format: :monthfull_day_year.to_sym) rescue value
        property[:values] = [parsed_date]
      end
      property
    end
  end

end
