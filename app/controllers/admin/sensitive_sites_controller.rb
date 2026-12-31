module Admin
  class SensitiveSitesController < BaseController
    before_action :administrators_only

    def index
      @unmarked_counts = SensitiveSite.unmarked_script_counts
      @total_counts = SensitiveSite.script_counts
      @sensitive_sites = SensitiveSite.all.sort_by { |site| [-@unmarked_counts.fetch(site.domain, 0), site.domain] }
      @suggestions = SensitiveSite.suggestions
    end

    def show
      @sensitive_site = SensitiveSite.find(params.expect(:id))
      @scripts = apply_pagination(@sensitive_site.unmarked_scripts.includes(:users, :localized_attributes).order(daily_installs: :desc, id: :asc), default_per_page: 100)
    end

    def new
      @sensitive_site = SensitiveSite.new
    end

    def create
      @sensitive_site = SensitiveSite.new(params.expect(sensitive_site: [:domain]))
      if @sensitive_site.save
        redirect_to admin_sensitive_site_path(@sensitive_site)
      else
        render :new, status: :unprocessable_content
      end
    end

    def destroy
      SensitiveSite.find(params.expect(:id)).destroy!
      # rubocop:disable-next Rails/I18nLocaleTexts
      redirect_to admin_sensitive_sites_path, notice: 'Sensitive site deleted'
    end

    def mark_sensitive
      sensitive_site = SensitiveSite.find(params.expect(:id))
      scripts = sensitive_site.unmarked_scripts.where(id: params[:script_ids]).to_a

      scripts.each do |script|
        Script.transaction do
          script.sensitive = true
          script.marked_adult_by_user = current_user
          # Old scripts may no longer pass validation, which shouldn't stop them from being marked.
          script.save!(validate: false)
          ModeratorAction.create!(script:, moderator: current_user, action_taken: :mark_adult, reason: "Script is for #{sensitive_site.domain}")
        end
      end

      flash[:notice] = "#{helpers.pluralize(scripts.size, 'script')} marked as adult content."
      redirect_to admin_sensitive_site_path(sensitive_site)
    end
  end
end
