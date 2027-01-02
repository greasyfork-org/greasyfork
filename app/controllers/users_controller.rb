require 'script_importer/script_syncer'
require 'uri'
require 'securerandom'

class UsersController < ApplicationController
  MAX_LIST_ENTRIES = 1000
  MAX_EMAIL_DOMAIN_BAN_USERS = 100

  include Webhooks
  include BrowserCaching

  skip_before_action :verify_authenticity_token, only: [:webhook]
  skip_before_action :handle_non_api_requests, only: [:webhook]

  before_action :authenticate_user!, except: [:show, :webhook, :index]
  before_action :authorize_for_moderators_only, only: [:ban, :do_ban, :unban, :do_unban, :mark_email_as_confirmed, :ban_with_ip, :ban_with_email_domain]
  before_action :check_read_only_mode, except: [:index, :show]
  before_action :disable_browser_caching!, only: [:edit_sign_in, :email_confirmation]
  before_action :handle_api_request, only: [:index, :show]

  def index
    with = {}

    if current_user&.moderator? && params[:email_domain].present?
      with[:email_domain] = params[:email_domain]
      @email_domain_too_large_to_ban = email_domain_users(params[:email_domain]).count > MAX_EMAIL_DOMAIN_BAN_USERS
    end

    case params[:banned]
    when '1'
      with[:banned] = true
    when '0'
      with[:banned] = false
    end

    case params[:author]
    when '1'
      with[:"#{script_subset}_script_count"] = { gte: 1 }
    when '0'
      with[:"#{script_subset}_script_count"] = 0
    end

    if current_user&.moderator? && params[:same_ip]
      other_user = User.find(params.expect(:same_ip))
      with[:ip] = other_user.current_sign_in_ip
    end

    order = case params[:sort]
            when 'name'
              { name: :asc }
            when 'scripts'
              { "#{script_subset}_script_count": :desc }
            when 'total_installs', 'daily_installs', 'ratings'
              { "#{script_subset}_script_#{params[:sort]}": :desc }
            when 'created_script'
              { "#{script_subset}_script_last_created": :desc }
            when 'updated_script'
              { "#{script_subset}_script_last_updated": :desc }
            when 'created'
              { created_at: :desc }
            else
              if params[:q].presence
                { _score: :desc }
              else
                { created_at: :desc }
              end
            end

    @users = PerformanceLogging.log_elasticsearch('User search', data: request.url) do
      apply_searchkick_pagination(User.search(
                                    params[:q].presence || '*',
                                    fields: [{ name: :word_middle }],
                                    where: with,
                                    order:,
                                    page: page_number,
                                    per_page: per_page(default: 100)
                                  ))
    end

    @user_script_counts = Script.listable(script_subset).joins(:authors).where(authors: { user_id: @users.map(&:id) }).group(:user_id).count

    respond_to do |format|
      format.html do
        @bots = 'noindex,follow' if !params[:sort].nil? || !params[:q].nil?
        @title = t('users.listing_title')
        @canonical_params = [:page, :per_page, :sort, :q]
        render layout: 'base'
      end
      format.json { render json: @users.to_a.as_json }
      format.jsonp { render json: @users.to_a.as_json, callback: clean_json_callback_param }
    end
  end

  def show
    @user = User.find(params.expect(:id))

    return if redirect_to_slug(@user, :id, retain_params: [:site])

    @same_user = !current_user.nil? && current_user.id == @user.id

    respond_to do |format|
      format.html do
        if @same_user && params[:site].is_a?(String)
          Notification.where(user: current_user, notification_type: :defunct_site,
                             item_type: 'DefunctSite', item_id: DefunctSite.where(domain: params[:site]).select(:id)).mark_read!
          load_notification_count
        end

        if @user.any_scripts?
          @by_sites = TopSitesService.get_top_by_sites(script_subset:, user_id: @user.id)

          scripts = (@same_user || (!current_user.nil? && current_user.moderator?)) ? @user.scripts : @user.scripts.listable_including_libraries(script_subset)
          scripts = scripts.includes(:users, :localized_attributes)
          @user_has_scripts = !scripts.empty?

          @libraries = scripts.not_deleted.where(script_type: :library)
          @unlisted_scripts = scripts.not_deleted.where(script_type: :unlisted)
          @deleted_scripts = scripts.deleted

          all_displayable_scripts = ScriptsController.apply_filters(scripts.not_deleted.where(script_type: :public), params.reverse_merge(language: 'all'), script_subset)
          @scripts = apply_pagination(all_displayable_scripts, default_per_page: 50)
          @other_site_script_count = (script_subset == :sleazyfork) ? @user.scripts.listable(:greasyfork).count : 0
        else
          @scripts = @libraries = @unlisted_scripts = @deleted_scripts = @scripts = all_displayable_scripts = Script.none
          @other_site_script_count = 0
        end

        if @user.banned?
          @bots = 'noindex'
        elsif [:per_page, :set, :site, :sort, :language].any? { |name| params[name].present? }
          @bots = 'noindex,follow'
        end

        @link_alternates = [
          { url: current_api_url_with_params(format: :json), type: 'application/json' },
          { url: current_api_url_with_params(format: :jsonp, callback: 'callback'), type: 'application/javascript' },
        ]
        @canonical_params = [:id, :page, :per_page, :set, :site, :sort, :language]

        if @same_user
          conversation_scope = @user.conversations.includes(:users, :stat_last_poster)
          @recent_conversations = conversation_scope.order(stat_last_message_date: :desc).where(stat_last_message_date: 1.month.ago..)
          @more_conversations = conversation_scope.count > @recent_conversations.count
          scripts_with_bad_hashes = @scripts.not_deleted.with_bad_integrity_hashes.load
          flash.now[:alert] ||= t('scripts.integrity_hashes.user_notice_html', script_links: scripts_with_bad_hashes.map { |script| view_context.render_script(script) }.join(', ').html_safe, count: scripts_with_bad_hashes.count) if scripts_with_bad_hashes.any?
        end

        @show_profile = @user.profile.present? && !@user.banned? && UserRestrictionService.new(@user).allow_posting_profile?

        @ad_method = choose_ad_method_for_user(displayed_scripts: all_displayable_scripts)

        render layout: 'base'
      end
      format.json do
        script_filter = ->(scripts) { ScriptsController.apply_filters(scripts, params.reverse_merge(language: 'all'), script_subset) }
        render json: @user.api_as_json(with_private_scripts: @same_user, script_filter:)
      end
      format.jsonp do
        script_filter = ->(scripts) { ScriptsController.apply_filters(scripts, params.reverse_merge(language: 'all'), script_subset) }
        render json: @user.api_as_json(with_private_scripts: @same_user, script_filter:), callback: clean_json_callback_param
      end
    end
  end

  def webhook_info
    @user = current_user
    if request.post?
      @user.generate_webhook_secret
      @user.save!
    end
    @webhook_url = user_webhook_url(@user, subdomain: 'api')
    @webhook_url_with_secret = user_webhook_url(@user, secret: @user.webhook_secret, subdomain: 'api') if @user.webhook_secret.present?
    @webhook_scripts = Script.not_deleted.joins(:authors).where(authors: { user_id: @user.id }).where('sync_identifier LIKE "https://github.com/%" OR sync_identifier LIKE "https://raw.githubusercontent.com/%" OR sync_identifier LIKE "https://bitbucket.org/%" OR sync_identifier LIKE "https://gitlab.com/%"')
  end

  def webhook
    user = User.find(params.expect(:user_id))
    user.with_lock do
      provider = webhook_provider
      result = case provider
               when :bitbucket then process_bitbucket_webhook(user)
               when :gitlab then process_gitlab_webhook(user)
               when :github then process_github_webhook(user)
               else WebhookResult.respond(status: :not_acceptable)
               end

      if result.response?
        Sentry.capture_message('Invalid webhook payload', level: :warning, extra: { provider: }) if result.response.status == :bad_request

        if result.response.body
          render json: result.response.body, status: result.response.status
        else
          head result.response.status
        end
      else
        process_webhook_changes(result.changed_files, result.repository_url, changelog_markup: result.changelog_markup)
      end
    end
  end

  def edit_sign_in; end

  def update_password
    if current_user.encrypted_password && !current_user.valid_password?(params[:password])
      current_user.errors.add(:current_password, :invalid)
      current_user.reload
      render :edit_sign_in
      return
    end

    if params[:new_password].blank?
      current_user.errors.add(:new_password, :invalid)
      current_user.reload
      render :edit_sign_in
      return
    end

    current_user.password = params[:new_password]
    current_user.password_confirmation = params[:new_password_confirmation]

    unless current_user.save
      current_user.reload
      render :edit_sign_in
      return
    end

    # password changed, have to sign in again
    bypass_sign_in(current_user)

    if current_user.require_secure_login? && !current_user.otp_required_for_login
      enable_2fa
      render :enable_2fa
      return
    end

    flash[:notice] = t('users.password_updated')
    redirect_to user_path(current_user)
  end

  def remove_password
    if current_user.identities.empty?
      flash[:notice] = t('users.cant_remove_password')
      redirect_to user_edit_sign_in_path
      return
    end
    current_user.encrypted_password = nil
    current_user.save!
    # password changed, have to sign in again
    bypass_sign_in(current_user)
    flash[:notice] = t('users.password_removed')
    redirect_to clean_redirect_param(:return_to) || user_edit_sign_in_path
  end

  def update_identity
    current_user.identities.each do |id|
      next unless id.provider == params[:provider]

      flash[:notice] = t('users.external_sign_in_updated', provider: Identity.pretty_provider(id.provider))
      id.syncing = params[:syncing]
      id.save
    end
    redirect_to user_edit_sign_in_path
  end

  def delete_identity
    if (current_user.identities.size == 1) && current_user.encrypted_password.nil?
      flash[:notice] = t('users.cant_remove_sign_in', provider: Identity.pretty_provider(params[:provider]))
      redirect_to user_edit_sign_in_path
      return
    end
    current_user.identities.each do |id|
      if id.provider == params[:provider]
        flash[:notice] = t('users.external_sign_in_removed', provider: Identity.pretty_provider(id.provider))
        id.delete
      end
    end
    redirect_to user_edit_sign_in_path
  end

  def ban
    @user = User.find(params.expect(:user_id))
  end

  def do_ban
    user = User.find(params.expect(:user_id))

    full_reason = t("reports.reason.#{params[:reason]}", locale: 'en')
    full_reason += ": #{params[:explanation]}" if params[:explanation].present?

    user.ban!(moderator: current_user, reason: full_reason) unless user.banned?
    user.lock_all_scripts!(reason: full_reason, moderator: current_user, delete_type: params[:delete_type]) if params[:delete_type].present?
    user.delete_all_comments!(by_user: current_user, spam: params[:reason] == Report::REASON_SPAM) if params[:delete_comments] == '1'
    flash[:notice] = "#{user.name} has been banned."
    redirect_to user
  end

  def unban
    @user = User.find(params.expect(:user_id))
  end

  def do_unban
    user = User.find(params.expect(:user_id))
    user.unban!(moderator: current_user, reason: params[:reason], undelete_scripts: params[:undelete_scripts] == '1')
    flash[:notice] = "#{user.name} has been unbanned."
    redirect_to user
  end

  def ban_with_ip
    other_user = User.find(params.expect(:same_ip))
    ip = other_user.current_sign_in_ip

    users_to_ban = PerformanceLogging.log_elasticsearch('User ban search', data: request.url) do
      User.search('*', where: { ip:, banned: false }).load
    end
    ban_users_as_spammers(users_to_ban)

    # rubocop:disable-next Rails/I18nLocaleTexts
    redirect_to users_path(same_ip: params[:same_ip]), notice: 'Users with this IP have been banned.'
  end

  def ban_with_email_domain
    email_domain = params.expect(:email_domain)
    users = email_domain_users(email_domain).to_a
    if users.size > MAX_EMAIL_DOMAIN_BAN_USERS
      # rubocop:disable-next Rails/I18nLocaleTexts
      redirect_to users_path(email_domain:), alert: 'Cannot ban an email domain with more than 100 users.'
      return
    end

    ban_users_as_spammers(users)

    # rubocop:disable-next Rails/I18nLocaleTexts
    redirect_to users_path(email_domain:), notice: 'Users with this email domain have been banned.'
  end

  def delete_info
    @user = current_user
    @bots = 'noindex'
  end

  def delete_start
    @user = current_user
    @user.delete_confirmation_key = SecureRandom.hex
    @user.delete_confirmation_expiry = 1.day.from_now
    @user.delete_confirmation_forum_content = params[:delete_forum_content] == '1'
    @user.save!(validate: false)
    UserMailer.delete_confirm(@user, site_name).deliver_later
    flash[:notice] = t('users.delete.confirmation_email_sent')
    redirect_to @user
  end

  def delete_confirm
    @user = current_user
    if params[:key].blank? || @user.delete_confirmation_key.blank? || params[:key] != @user.delete_confirmation_key
      @error = t('users.delete.confirmation.key_mismatch')
    elsif @user.delete_confirmation_expiry.nil? || DateTime.now > @user.delete_confirmation_expiry
      @error = t('users.delete.confirmation.request_expired')
    end
  end

  def delete_complete
    @user = current_user
    if params[:cancel].present?
      @user.update!(delete_confirmation_key: nil, delete_confirmation_expiry: nil, delete_confirmation_forum_content: false)
      flash[:notice] = t('users.delete.confirmation.cancelled')
    elsif params[:key].blank? || @user.delete_confirmation_key.blank? || params[:key] != @user.delete_confirmation_key
      flash[:alert] = t('users.delete.confirmation.key_mismatch')
    elsif @user.delete_confirmation_expiry.nil? || DateTime.now > @user.delete_confirmation_expiry
      flash[:alert] = t('users.delete.confirmation.request_expired')
    else
      User.transaction do
        if @user.delete_confirmation_forum_content?
          @user.discussions.find_each(&:destroy!)
          @user.comments.find_each(&:destroy!)
        end
        @user.destroy!
      end
      sign_out @user
      flash[:alert] = t('users.delete.confirmation.completed')
    end
    redirect_to root_path
  end

  def send_confirmation_email
    current_user.send_confirmation_instructions
    flash[:notice] = t('devise.confirmations.send_instructions')
    redirect_to user_path(current_user)
  end

  def email_confirmation
    return head :not_found unless ConfirmationMailbox.enabled? && current_user.awaiting_email_confirmation?

    @confirmation_email = current_user.pending_reconfirmation? ? current_user.unconfirmed_email : current_user.email
    @confirmation_token = InboundEmailConfirmationToken.generate(current_user)
  end

  def mark_email_as_confirmed
    user = User.find(params.expect(:id))
    user.confirm
    user.save
    # rubocop:disable-next Rails/I18nLocaleTexts
    redirect_to user_path(user), notice: 'Email marked as confirmed'
  end

  def dismiss_announcement
    current_user&.announcement_seen!(params[:key])
    respond_to do |format|
      format.html do
        redirect_to root_path
      end
      format.js do
        head :ok
      end
    end
  end

  NOTIFICATION_KEYS = [
    Notification::NOTIFICATION_TYPE_NEW_CONVERSATION,
    Notification::NOTIFICATION_TYPE_NEW_MESSAGE,
    Notification::NOTIFICATION_TYPE_REPORT_RESOLVED_REPORTER,
    Notification::NOTIFICATION_TYPE_REPORT_FILED_REPORTED,
    Notification::NOTIFICATION_TYPE_REPORT_RESOLVED_REPORTED,
    Notification::NOTIFICATION_TYPE_NEW_COMMENT,
    Notification::NOTIFICATION_TYPE_MENTION,
    Notification::NOTIFICATION_TYPE_CONSECUTIVE_BAD_RATINGS,
    Notification::NOTIFICATION_TYPE_DEFUNCT_SITE,
  ].freeze

  def notification_settings
    @user = current_user
    @notification_settings = {}
    NOTIFICATION_KEYS.each do |notification_key|
      @notification_settings[notification_key] = UserNotificationSetting.delivery_types_for_user(@user, notification_key)
    end
  end

  def update_notification_settings
    User.transaction do
      current_user.update!(params.expect(user: [:subscribe_on_discussion, :subscribe_on_comment, :subscribe_on_script_discussion, :subscribe_on_conversation_starter, :subscribe_on_conversation_receiver]))
      NOTIFICATION_KEYS.each do |notification_key|
        UserNotificationSetting.update_delivery_types_for_user(current_user, notification_key, params.dig(:notification_settings, notification_key) || [])
      end
      current_user.discussion_subscriptions.destroy_all if params[:unsubscribe_all_discussions] == '1'
      current_user.conversation_subscriptions.destroy_all if params[:unsubscribe_all_conversations] == '1'
    end
    flash[:notice] = t('users.notifications.save_success')
    redirect_to user_path(current_user)
  end

  def unsubscribe_all
    current_user.unsubscribe_all!
    flash[:notice] = t('users.notifications.unsubscribe_all_success')
    redirect_to user_path(current_user)
  end

  def unsubscribe_email
    current_user.unsubscribe_email!
    flash[:notice] = t('users.notifications.unsubscribe_email_success')
    redirect_to user_path(current_user)
  end

  def enable_2fa
    @return_to = params[:return_to]
    @new_otp_secret = User.generate_otp_secret
  end

  def disable_2fa
    unless current_user.otp_required_for_login
      flash[:alert] = t('users.2fa_disabled_already')
      redirect_to user_edit_sign_in_path
      return
    end

    current_user.otp_required_for_login = false
    current_user.otp_secret = nil
    current_user.save!
    flash[:notice] = t('users.2fa_disabled')
    redirect_to user_edit_sign_in_path
  end

  def confirm_2fa
    current_user.otp_secret = params[:otp_secret]
    current_user.save!
    unless current_user.validate_and_consume_otp!(params[:code])
      flash[:alert] = t('users.2fa_enable_code_incorrect')
      enable_2fa
      render :enable_2fa
      return
    end

    current_user.otp_required_for_login = true
    current_user.save!
    flash[:notice] = t('users.2fa_enabled')
    redirect_to clean_redirect_param(:return_to) || user_edit_sign_in_path
  end

  private

  def email_domain_users(email_domain)
    User.where(email_domain:).limit(MAX_EMAIL_DOMAIN_BAN_USERS + 1)
  end

  def ban_users_as_spammers(users)
    full_reason = t("reports.reason.#{Report::REASON_SPAM}", locale: 'en')
    users.each do |user|
      next if user.banned?

      user.ban!(moderator: current_user, reason: full_reason, delete_scripts: true)
      user.delete_all_comments!(by_user: current_user, spam: true)
    end
  end
end
