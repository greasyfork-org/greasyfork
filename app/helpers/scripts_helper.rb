require 'memo_wise'

module ScriptsHelper
  prepend MemoWise

  BY_SITE_PARAM_PATTERN = /[a-z0-9\-.*]+/i
  BY_SITE_PARAM_FULL_STRING_PATTERN = /\A#{BY_SITE_PARAM_PATTERN}\z/
  AI_EXPLANATION_PROMPT = <<~PROMPT.squish.freeze
    Explain the functionality of this script, including what it changes on websites and any significant data access or network requests.
    First analyze the raw source code at %<source_url>s. If that URL is inaccessible or the source appears cut off, use the HTML code page at %<html_code_url>s.
    The script's show page is %<show_url>s; use it only as supplementary context to help explain the code, not as an authoritative source.
    Its description and metadata may be inaccurate or incomplete, so verify claims against the source code.
    Respond in %<response_language>s. If you cannot access the code from either source, ask me to paste it.
  PROMPT

  def script_ai_explanation_link(script, script_version)
    site_host = script.sensitive ? 'sleazyfork.org' : 'greasyfork.org'
    source_url = script.code_url(sleazy: script.sensitive, version_id: script_version.id, force_production: true, short: true)
    html_code_url = "https://#{site_host}/scripts/#{script.id}/code"
    show_url = "https://#{site_host}/scripts/#{script.id}"
    response_language = request_locale.best_name(in_locale: :en)
    prompt = format(AI_EXPLANATION_PROMPT, source_url:, html_code_url:, show_url:, response_language:)
    link_to(t('scripts.explain_with_claude'), "https://claude.ai/new?q=#{ERB::Util.url_encode(prompt)}", class: 'ai-explanation-link', target: '_blank', rel: 'noopener noreferrer')
  end

  def script_tab_link(path, label, additional_current_check: false)
    label = "<span>#{h label}</span>".html_safe

    return "<li class=\"current\" aria-current=\"page\">#{label}</li>".html_safe if current_page?(path) || additional_current_check

    "<li>#{link_to(label, path, rel: (path.include?('version=') ? :nofollow : nil))}</li>".html_safe
  end

  def script_list_link(label, sort: nil, site: nil, set: nil, default_sort: nil, language: nil, filter_locale: nil, rel: nil, by: nil)
    is_link = true
    is_minified = action_name == 'minified'
    is_code_search = action_name == 'code_search'
    is_libraries = action_name == 'libraries'
    # sets can have a different default
    sort_param_to_use = (sort == default_sort) ? nil : sort
    rel ||= (set.present? || filter_locale.present? || params[:q].present?) ? :nofollow : nil
    if sort == params[:sort] && site == params[:site] && set.to_i == params[:set].to_i && language == params[:language].presence && by == params[:by]
      l = label
      is_link = false
    elsif is_libraries
      l = link_to(label, libraries_scripts_path(sort: sort_param_to_use, q: params[:q].presence, set:, by:), rel:)
    elsif is_minified
      l = link_to(label, minified_scripts_path(sort: sort_param_to_use), rel:)
    elsif is_code_search
      l = link_to(label, code_search_scripts_path(sort: sort_param_to_use, c: params[:c], language:, by:, elasticsearch: params[:elasticsearch], include_deleted: params[:include_deleted]), rel:)
    elsif site.nil?
      l = link_to(label, { sort: sort_param_to_use, site: nil, set:, q: params[:q].presence, language:, filter_locale:, by:, **advanced_search_params }, rel:)
    elsif params[:controller] == 'users'
      l = link_to(label, { sort: sort_param_to_use, site:, set:, language:, filter_locale: }, rel:)
    else
      l = link_to label, by_site_scripts_path(sort: sort_param_to_use, site:, set:, q: params[:q].presence, language:, filter_locale:, by:, **advanced_search_params), rel:
    end
    list_option(l, current: !is_link)
  end

  def script_applies_to_list_contents(script)
    sats_with_domains, sats_without_domains = script.script_applies_tos.partition(&:domain?)
    accepted_defunct_domains = DefunctSite.accepted.where(domain: sats_with_domains.map(&:domain_text)).pluck(:domain)

    by_sites = TopSitesService.script_counts_for_sites(sites: sats_with_domains.map(&:domain_text), script_subset:)

    return (
      sats_with_domains.map do |sat|
        content_for_script_applies_to_that_has_domain(sat, count_of_other_scripts_with_sat(sat, script, by_sites), accepted_defunct_domains:)
      end +
      sats_without_domains.map { |sat| tag.code(sat.text) }
    )
  end

  def license_display(script)
    return link_to(script.license.code, script.license.url, title: script.license.name) if script.license&.url
    return script.license.code if script.license
    return tag.i { I18n.t('scripts.no_license') } if script.license_text.nil?

    name_and_url_match = /\A(.+); (.+)\z/.match(script.license_text)
    if name_and_url_match
      name, url = name_and_url_match.captures.map(&:strip)
      return link_to(name, url, rel: :nofollow) if URI::DEFAULT_PARSER.make_regexp(%w[http https]).match?(url)
    end

    return script.license_text
  end

  def promoted_script(for_script)
    return nil if current_user && !current_user.show_ads
    return nil unless for_script.promoted_script

    if sleazy?
      # Only promote sleazy scripts on sleazy
      return for_script.promoted_script if for_script.promoted_script.sensitive

      return nil
    end

    # Only promote greasy scripts on greasy
    return for_script.promoted_script unless for_script.promoted_script.sensitive

    return nil
  end
  memo_wise :promoted_script

  def render_script(script, locale: nil, full_url: false, skip_link: false, precomputed_name: nil)
    precomputed_name ||= script.name(locale || request_locale)
    return precomputed_name if skip_link

    href = full_url ? script_url(script, locale: locale || request_locale.code) : script_path(script, locale: locale || request_locale.code)
    link_to(precomputed_name, href, class: 'script-link')
  end

  private

  def content_for_script_applies_to_that_has_domain(sat, count_of_other_scripts, accepted_defunct_domains:)
    if accepted_defunct_domains.exclude?(sat.domain_text) && !sat.site_application.blocked && count_of_other_scripts > 0
      title = t('scripts.applies_to_link_title', count: count_of_other_scripts, site: sat.text)
      return link_to(sat.text, by_site_scripts_path(site: sat.domain_text), { title: })
    end
    return sat.text
  end

  def count_of_other_scripts_with_sat(script_applies_to, script, by_sites)
    count = by_sites[script_applies_to.domain_text]
    return 0 if count.nil? || count == 0

    # take this one out of the count if it's a listable
    return count - (script.listable? ? 1 : 0)
  end

  def similarity_string(score)
    key = ScriptsController::DERIVATIVE_SCORES.find { |_key, min_score| score >= min_score }&.first || 'none'
    t("scripts.similarity_score.#{key}")
  end

  # A single note per compared snippet. When both sides are cut, the larger omission is reported.
  def common_source_truncation_note(match, **)
    omissions = [match.fetch(:other_script), match.fetch(:script)].map do |sections|
      [sections.sum { |section| section.fetch(:omitted_lines) }, sections.sum { |section| section.fetch(:omitted_bytes) }]
    end
    lines, bytes = omissions.max_by(&:last)
    return if bytes.zero?

    "#{pluralize(lines, 'line')} (#{number_to_human_size(bytes)}) omitted."
  end

  def source_with_highlights(code, section)
    source_start, source_end = section.fetch(:source_range)
    highlighted_source = ''.html_safe
    line_number = section.fetch(:first_line_number)
    line_start = source_start
    highlight_start, highlight_end = section.fetch(:highlight)
    binary_code = code.b

    while line_start < source_end
      newline_position = binary_code.index("\n".b, line_start)
      line_end = [newline_position ? newline_position + 1 : code.bytesize, source_end].min
      content_end = (line_end > line_start && code.getbyte(line_end - 1) == 10) ? line_end - 1 : line_end
      line_content = code.byteslice(line_start, content_end - line_start).to_s.force_encoding(code.encoding)
      line_highlight_start = [highlight_start, line_start].max
      line_highlight_end = [highlight_end, content_end].min

      highlighted_source << tag.span(class: 'common-source-line') do
        number = tag.span(line_number, class: 'common-source-line-number', 'aria-hidden': true)
        content = if line_highlight_start < line_highlight_end
                    before = h(code.byteslice(line_start, line_highlight_start - line_start).to_s.force_encoding(code.encoding))
                    match = tag.mark(
                      h(code.byteslice(line_highlight_start, line_highlight_end - line_highlight_start).to_s.force_encoding(code.encoding)),
                      class: 'common-source-location'
                    )
                    after = h(code.byteslice(line_highlight_end, content_end - line_highlight_end).to_s.force_encoding(code.encoding))
                    before + match + after
                  else
                    h(line_content)
                  end
        number + content
      end
      line_start = line_end
      line_number += 1
    end
    highlighted_source
  end

  def render_script_badge(key)
    text = t("scripts.badges.#{key}.short")
    title = t("scripts.badges.#{key}.long")
    tag.span(class: "badge badge-#{key}", title: (text == title) ? nil : title) { text }
  end

  def delete_reason(script)
    report = script.report_that_deleted
    reason = ''
    reason += link_to(t('reports.name', id: report.id), report_path(report)) if report
    if script.delete_reason.present?
      reason += ' ' if reason.present?
      reason += "\"#{script.delete_reason}\""
    end
    reason.html_safe
  end

  def search_comparator_field(field_name, include_equals: false)
    field = field_name.to_s.parameterize
    return tag.select(id: "search-#{field}-operator", name: "#{field}_operator") do
      options = []
      options << tag.option('>', value: 'gt', selected: params["#{field}_operator"] == 'gt')
      options << tag.option('<', value: 'lt', selected: params["#{field}_operator"] == 'lt')
      options << tag.option('=', value: 'eq', selected: params["#{field}_operator"] == 'eq') if include_equals
      safe_join(options)
    end
  end

  def advanced_search_params(exclude_blank: true)
    rv = {}
    ScriptListings::ADVANCED_SEARCH_FIELDS.each do |name, options|
      next if exclude_blank && params[name].blank?

      rv[name] = params[name]
      operator_param = :"#{name}_operator"
      rv[operator_param] = params[operator_param] if params[operator_param].present?
      rv[:tz] ||= params[:tz] if options[:type] == :datetime && (!exclude_blank || params[:tz].present?)
    end

    rv
  end

  def advanced_search_applied?
    advanced_search_params.any?
  end

  def regular_search_params
    params.slice(:sort, :site, :q, :language, :filter_locale, :by).permit!
  end

  def all_search_params
    regular_search_params.merge(advanced_search_params)
  end

  def current_script_listing_path(**args)
    (params[:site].present? && BY_SITE_PARAM_FULL_STRING_PATTERN.match?(params[:site])) ? by_site_scripts_path(params[:site], **args) : scripts_path(**args)
  end
end
