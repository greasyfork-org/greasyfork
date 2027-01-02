class DefunctSitesController < ApplicationController
  before_action :authenticate_user!, only: [:create, :accept, :reject]
  before_action :administrators_only, only: [:accept, :reject]
  before_action :check_read_only_mode, only: [:create, :accept, :reject]

  def index
    @defunct_site = DefunctSite.new
    load_sites
  end

  def create
    DefunctSite.suggest!(params.expect(defunct_site: [:domain])[:domain], current_user)
    redirect_to defunct_sites_path
  rescue ActiveRecord::RecordInvalid => e
    @defunct_site = e.record
    load_sites
    render :index, status: :unprocessable_content
  end

  def accept
    review('accepted')
  end

  def reject
    review('rejected')
  end

  private

  def load_sites
    sites = DefunctSite.order(:domain)
    sites = sites.where(domain: params[:site]) if params[:site].is_a?(String)
    @status_filter = params[:status] if DefunctSite.statuses.key?(params[:status])
    sites = sites.where(status: @status_filter) if @status_filter
    @defunct_sites = apply_pagination(sites, default_per_page: 50)
    @script_counts_by_domain = {}
    return unless current_user&.administrator?

    domains = @defunct_sites.select(&:accepted?).map(&:domain)
    @script_counts_by_domain = Script.not_deleted.joins(:site_applications)
                                     .where(site_applications: { domain_text: domains })
                                     .group('site_applications.domain_text').distinct.count(:id)
  end

  def review(status)
    defunct_site = DefunctSite.find(params.expect(:id))
    defunct_site.review!(status, current_user)
    redirect_to defunct_sites_path
  rescue ActiveRecord::RecordInvalid => e
    raise unless e.record == defunct_site && !defunct_site.pending?

    render_error(409, 'This suggestion has already been reviewed.')
  end
end
