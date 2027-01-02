class DefunctSiteMailer < ApplicationMailer
  def notify(defunct_site, user, locale)
    set_locale(locale)
    unsubscribe_for_user(user)
    @defunct_site = defunct_site
    @user = user
    @scripts = defunct_site.scripts.joins(:authors).where(authors: { user_id: user.id }).includes(:localized_attributes).order(:id)
    @script_locale = Locale.fetch_locale(locale)
    mail(to: user.email, subject: t('mailers.defunct_site.subject', domain: defunct_site.domain))
  end
end
