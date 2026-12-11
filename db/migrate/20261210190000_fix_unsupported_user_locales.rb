class FixUnsupportedUserLocales < ActiveRecord::Migration[8.1]
  class MigrationLocale < ActiveRecord::Base
    self.table_name = 'locales'
  end

  class MigrationUser < ActiveRecord::Base
    self.table_name = 'users'
  end

  def up
    supported = MigrationLocale.where(code: Rails.application.config.available_locales).pluck(:code, :id).to_h
    MigrationLocale.where.not(code: supported.keys).find_each do |locale|
      language = locale.code.split('-').first
      matching_codes = supported.keys.select { |code| code.start_with?("#{language}-") }
      matching_code = if %w[zh-HK zh-MO].include?(locale.code) && supported.key?('zh-TW')
                        'zh-TW'
                      elsif supported.key?(language)
                        language
                      elsif matching_codes.one?
                        matching_codes.first
                      end
      MigrationUser.where(locale_id: locale.id).update_all(locale_id: supported[matching_code])
    end
  end
end
