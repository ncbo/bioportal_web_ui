class ErrorsController < ApplicationController
  layout :determine_layout

  skip_before_action :domain_ontology_set, :init_trial_license
  before_action :set_error_page_defaults

  def forbidden
    @error_message = request.env['action_dispatch.exception']&.message.presence ||
                     t('application.forbidden_message')

    if request.xhr?
      render plain: @error_message, status: :forbidden
    else
      render_error(:forbidden, @error_message)
    end
  end

  def not_found
    if request.xhr?
      exception = request.env['action_dispatch.exception']
      message = exception.is_a?(NotFoundError) ? exception.message : t('application.not_found_message')
      render plain: message, status: :not_found
    else
      render_error(:not_found, 'Not Found')
    end
  end

  def internal_server_error
    render_error(:internal_server_error, 'Internal Server Error')
  end

  private

  def render_error(status, message)
    respond_to do |format|
      format.html { render status: status }
      format.any { render plain: message, status: status }
    end
  end

  def set_error_page_defaults
    @subdomain_filter = { active: false, name: '', acronym: '' }
  end
end
