# frozen_string_literal: true

# Serves the ontology Properties tab: the lazily expanding property tree and
# the property details pane.
class PropertiesController < ApplicationController
  include TurboHelper
  include PropertiesHelper

  SUBMISSION_ATTRIBUTES = 'uriRegexPattern,preferredNamespaceUri,naturalLanguage'

  before_action :require_property_id, only: %i[show show_children]

  def index
    load_ontology(params[:ontology])
    @root = OpenStruct.new(children: tree_children)
    not_found(@root.children.errors.join) if @root.children.respond_to?(:errors)

    @property = selected_property
    render inline: property_tree_html(@root, @property, id: 'properties_sorted_list_view-page-1')
  end

  def show
    unless turbo_frame_request?
      redirect_to(ontology_path(id: params[:ontology], p: 'properties', propertyid: params[:id], lang: request_lang))
      return
    end

    @acronym = params[:ontology]
    @property = get_property(params[:id], @acronym, include: 'all')
    render partial: 'show'
  end

  def show_children
    load_ontology(params[:ontology])
    @property = property_with_children(params[:propertyid])

    link_id = helpers.child_id(@property)
    render turbo_stream: [
      replace("#{link_id}_open_link") { TreeLinkComponent.tree_close_icon },
      replace("#{link_id}_childs") { property_tree_html(@property, @property, sub_tree: true) }
    ]
  end

  private

  def require_property_id
    not_found(t('application.not_found_message')) if (params[:id] || params[:propertyid]).blank?
  end

  def load_ontology(acronym)
    @ontology = LinkedData::Client::Models::Ontology.find_by_acronym(acronym).first
    ontology_not_found(acronym) if @ontology.nil?
    @submission = @ontology.explore.latest_submission(include: SUBMISSION_ATTRIBUTES)
  end

  def property_tree_html(root, selected, **options)
    helpers.property_tree_component(root, selected, @ontology.acronym, **options)
  end

  def selected_property
    return @root.children.first if params[:propertyid].blank?

    get_property(params[:propertyid], @ontology.acronym)
  end

  # The path from the roots down to the requested property when one is given, otherwise the roots.
  def tree_children
    acronym = @ontology.acronym
    return property_roots(acronym) if params[:propertyid].blank?

    LinkedData::Client::HTTP.get("/ontologies/#{acronym}/properties/#{CGI.escape(params[:propertyid])}/tree",
                                 { lang: request_lang })
  end

  def property_roots(acronym)
    LinkedData::Client::HTTP.get("/ontologies/#{acronym}/properties/roots", { lang: request_lang })
  end

  def property_with_children(id)
    acronym = @ontology.acronym
    property = get_property(id, acronym)
    property.children = LinkedData::Client::HTTP.get("/ontologies/#{acronym}/properties/#{CGI.escape(id)}/children",
                                                     { lang: request_lang })
    property
  end
end
