# Run with `LIMIT=100 SHOW_DIFFS=1 bundle exec rails runner -e development script/compare_markdown_renderers.rb`.
# SHOW_DIFFS prints stored content; omit it for aggregate counts only.
require 'diffy'

limit = Integer(ENV.fetch('LIMIT', '100'), 10)
raise 'LIMIT must be positive' unless limit.positive?

show_diffs = ENV['SHOW_DIFFS'] == '1'
helper = ApplicationController.helpers
sources = {
  'comments' => Comment.where(text_markup: 'markdown').order(id: :desc).limit(limit).pluck(:id, :text).map { |id, text| [id, text, nil] },
  'profiles' => User.where(profile_markup: 'markdown').where.not(profile: [nil, '']).order(id: :desc).limit(limit).pluck(:id, :profile).map { |id, text| [id, text, nil] },
  'script attributes' => LocalizedScriptAttribute.where(value_markup: 'markdown').order(id: :desc).limit(limit).pluck(:id, :attribute_value, :sync_identifier),
}

def normalize_rendered_html(html)
  fragment = Nokogiri::HTML.fragment(html)
  fragment.traverse do |node|
    next unless node.text?
    next if node.ancestors.any? { |ancestor| %w[pre code].include?(ancestor.name) }

    if node.text.strip.empty? && (node.parent.fragment? || %w[ul ol table thead tbody tr].include?(node.parent.name))
      node.remove
    else
      node.content = node.text.gsub(/\s+/, ' ')
    end
  end
  fragment.to_html
end

renderers = [:redcarpet, :commonmarker].freeze
renderers.each { |renderer| helper.format_user_text('Warmup', 'markdown', markdown_renderer: renderer) }
total_timings = Hash.new(0.0)
total_records = 0

puts 'Rendering times include sanitization and relative URL rewriting; database reads and comparison are excluded.'
sources.each do |name, rows|
  exact_matches = 0
  normalized_matches = 0
  timings = Hash.new(0.0)

  rows.each_with_index do |(id, text, relative_url_base), index|
    rendered = {}
    (index.even? ? renderers : renderers.reverse).each do |renderer|
      started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      rendered[renderer] = helper.format_user_text(text, 'markdown', relative_url_base:, markdown_renderer: renderer)
      timings[renderer] += Process.clock_gettime(Process::CLOCK_MONOTONIC) - started_at
    end
    redcarpet = rendered[:redcarpet]
    commonmarker = rendered[:commonmarker]
    exact_matches += 1 if redcarpet == commonmarker

    normalized_redcarpet = normalize_rendered_html(redcarpet)
    normalized_commonmarker = normalize_rendered_html(commonmarker)
    if normalized_redcarpet == normalized_commonmarker
      normalized_matches += 1
    elsif show_diffs
      puts "\n#{name} #{id} (- Redcarpet, + Commonmarker):"
      puts Diffy::Diff.new(normalized_redcarpet, normalized_commonmarker).to_s(:text)
    end
  end

  puts "#{name}: #{rows.size} sampled, #{exact_matches} exact matches, #{normalized_matches} matches after HTML/whitespace normalization"
  next if rows.empty?

  renderers.each do |renderer|
    total_timings[renderer] += timings[renderer]
    puts format('  %<renderer>s: %<total>.2f ms total, %<average>.3f ms/record', renderer:, total: timings[renderer] * 1000, average: timings[renderer] * 1000 / rows.size)
  end
  total_records += rows.size
end

if total_records.positive?
  puts "Total: #{total_records} records"
  renderers.each do |renderer|
    puts format('  %<renderer>s: %<total>.2f ms total, %<average>.3f ms/record', renderer:, total: total_timings[renderer] * 1000, average: total_timings[renderer] * 1000 / total_records)
  end
  puts format('  commonmarker / redcarpet: %<ratio>.2fx', ratio: total_timings[:commonmarker] / total_timings[:redcarpet]) if total_timings[:redcarpet].positive?
end
