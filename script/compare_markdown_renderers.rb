# Run with `LIMIT=100 DIFF_LIMIT=3 bundle exec rails runner -e development script/compare_markdown_renderers.rb`.
# DIFF_LIMIT prints the first N unresolved differences; SHOW_DIFFS=1 prints all unresolved differences.
# Both options print stored content.
require 'diffy'
require 'digest'

limit = Integer(ENV.fetch('LIMIT', '100'), 10)
raise 'LIMIT must be positive' unless limit.positive?

diff_limit = ENV['DIFF_LIMIT']&.then { |value| Integer(value, 10) }
raise 'DIFF_LIMIT must not be negative' if diff_limit&.negative?

show_diffs = ENV['SHOW_DIFFS'] == '1' || !diff_limit.nil?
diffs_shown = 0
helper = ApplicationController.helpers
sources = {
  'comments' => Comment.where(text_markup: 'markdown').order(id: :desc).limit(limit).pluck(:id, :text).map { |id, text| [id, text, nil] },
  'profiles' => User.where(profile_markup: 'markdown').where.not(profile: [nil, '']).order(id: :desc).limit(limit).pluck(:id, :profile).map { |id, text| [id, text, nil] },
  'script attributes' => LocalizedScriptAttribute.where(value_markup: 'markdown').order(id: :desc).limit(limit).pluck(:id, :attribute_value, :sync_identifier),
}

# Reviewed snapshots are specific to both outputs, so later changes remain visible.
accepted_snapshots = {
  ['comments', 662_338] => %w[
    afd170e1c59dded81c1c9fa4a79f277a8570b6db9a2ef51872b02f63ff6a931b
    8a42b2b3ab92741b438f3b6644b367dbf91e9a779b7073d47c184a024007c30c
  ],
}

def normalize_rendered_html(html)
  fragment = Nokogiri::HTML.fragment(html)
  fragment.css('p').each do |paragraph|
    next unless paragraph.attribute_nodes.empty?
    next if paragraph.ancestors.any? { |ancestor| %w[pre code].include?(ancestor.name) }
    next unless paragraph.children.all? { |child| child.text? && child.text.match?(/\A[ \t\r\n\f]*\z/) }

    paragraph.remove
  end
  fragment.xpath('.//text()').each do |node|
    previous = node.previous_sibling
    next unless previous&.text?

    previous.content = previous.text + node.text
    node.remove
  end
  fragment.traverse do |node|
    next unless node.text?
    next if node.ancestors.any? { |ancestor| %w[pre code].include?(ancestor.name) }

    node.content = node.text.gsub(/\s+/, ' ').delete_prefix(' ').delete_suffix(' ')
    node.remove if node.text.empty?
  end
  fragment.css('p').each do |paragraph|
    code = paragraph.children.first
    next unless paragraph.children.one? && code.name == 'code' && code.attribute_nodes.empty?
    next unless code.children.one? && code.children.first.text?
    next if paragraph.ancestors.any? { |ancestor| %w[pre code].include?(ancestor.name) }

    text = code.children.first
    text.content = text.text.sub(/\A[ \t]+/, '').sub(/[ \t]+\z/, '')
  end
  fragment.css('li').each do |item|
    line_break = item.children.last
    next unless line_break&.name == 'br' && line_break.attribute_nodes.empty?
    next unless line_break.previous_sibling&.text?
    next if item.ancestors.any? { |ancestor| %w[pre code].include?(ancestor.name) }

    line_break.remove
  end
  loop do
    reversed = fragment.css('strong > em').select do |emphasis|
      strong = emphasis.parent
      strong.attribute_nodes.empty? && emphasis.attribute_nodes.empty? && strong.children.one? &&
        strong.ancestors.none? { |ancestor| %w[pre code].include?(ancestor.name) }
    end
    break if reversed.empty?

    reversed.each do |emphasis|
      strong = emphasis.parent
      strong.replace(emphasis)
      emphasis.children.to_a.each { |child| strong.add_child(child) }
      emphasis.add_child(strong)
    end
  end
  fragment.css('pre').each do |element|
    last_node = element
    last_node = last_node.children.last while last_node.children.any?
    next unless last_node.text?

    last_node.content = last_node.content.delete_suffix("\n")
    code = element.children.first
    next unless element.attribute_nodes.empty? && element.children.one? && code.name == 'code' &&
                code.attribute_nodes.empty? && code.children.one? && code.children.first.text?

    text = code.children.first
    text.content = text.text.gsub(/[ \t]+(?=\n|\z)/, '')
  end

  preceding_image_blocks = %w[p ol]
  fragment.element_children.select { |element| element.name == 'p' }.each do |paragraph|
    next unless paragraph.attribute_nodes.empty? && paragraph.children.one? && paragraph.children.first.name == 'img'

    previous = paragraph.previous_sibling&.name
    next unless preceding_image_blocks.include?(previous) && paragraph.next_sibling&.name == 'p'

    paragraph.replace(paragraph.children.first)
  end

  penultimate = fragment.children[-2]
  if penultimate&.name == 'p' && penultimate.attribute_nodes.empty? &&
     penultimate.previous_element&.name == 'p' && fragment.children.last&.name == 'p' &&
     penultimate.children.length == 1 && penultimate.children.first.name == 'br' &&
     penultimate.children.first.attribute_nodes.empty?
    penultimate.replace(penultimate.children.first)
  end

  last = fragment.children.last
  if last && last.previous_element&.name == 'p'
    video = if last.name == 'p' && last.attribute_nodes.empty? && last.children.length == 1 && last.children.first.name == 'video'
              last.children.first
            elsif last.name == 'video'
              last
            end
    if video&.children&.all? { |node| node.text? && node.text.strip.empty? }
      video.children.remove
      last.replace(video) unless last == video
    end
  end
  fragment.to_html
end

def accepted_comparison_key(html)
  fragment = Nokogiri::HTML.fragment(normalize_rendered_html(html))
  fragment.traverse do |node|
    next unless node.text?
    next if node.ancestors.any? { |ancestor| %w[pre code].include?(ancestor.name) }

    node.content = node.text.gsub(/ ?([[:punct:]]) ?/, '\1')
  end
  fragment.to_html
end

def accepted_difference_reason(redcarpet, commonmarker)
  red_fragment = Nokogiri::HTML.fragment(redcarpet)
  common_fragment = Nokogiri::HTML.fragment(commonmarker)
  reasons = []
  red_fragment.css('em').each do |emphasis|
    previous = emphasis.previous_sibling
    next unless emphasis.attribute_nodes.empty? && emphasis.children.length == 1 && emphasis.children.first.text?
    next unless previous&.text? && previous.text.end_with?('*') && emphasis.text.end_with?(' *')
    next if emphasis.ancestors.any? { |ancestor| %w[pre code].include?(ancestor.name) }

    emphasis.replace(Nokogiri::XML::Text.new("*#{emphasis.text}*", red_fragment.document))
    reasons << 'trailing-space emphasis'
  end

  red_code = red_fragment.css('pre > code').map(&:text)
  common_fragment.css('pre > code').each do |code|
    next unless code.children.one? && code.children.first.text?

    expanded = code.text.gsub(/^[ \t]*\t[ \t]*/) do |indent|
      indent.each_char.reduce('') { |result, char| result + ((char == "\t") ? (' ' * (4 - (result.length % 4))) : char) }
    end
    next if expanded == code.text || red_code.exclude?(expanded)

    code.content = expanded
    reasons << 'code indentation tabs'
  end

  fenced_code = common_fragment.css('li > pre').filter_map do |pre|
    next unless pre.attribute_nodes.empty? && pre.children.length == 1

    code = pre.children.first
    next unless code.name == 'code' && code.attribute_nodes.empty? && code.children.all?(&:text?)

    code.text
  end
  red_fragment.css('li > code').each do |code|
    next unless code.attribute_nodes.empty? && code.children.all?(&:text?)

    _info, separator, body = code.text.partition("\n")
    next if separator.empty? || !body.end_with?("\n") || fenced_code.exclude?(body.delete_suffix("\n"))

    code.content = body.delete_suffix("\n")
    pre = Nokogiri::XML::Node.new('pre', red_fragment.document)
    code.replace(pre)
    pre.add_child(code)
    previous = pre.previous_sibling
    previous.content = previous.text.delete_suffix(' ') if previous&.text?
    following = pre.next_sibling
    following.content = following.text.delete_prefix(' ') if following&.text?
    reasons << 'fenced code in list item'
  end

  red_fragment.css('ol').each do |list|
    item = list.element_children.last
    next unless item&.name == 'li'

    nested = item.element_children.last
    next unless nested&.name == 'ul'
    next unless nested.next_sibling.nil? || (nested.next_sibling.text? && nested.next_sibling.text.strip.empty? && nested.next_sibling.next_sibling.nil?)
    next if list.ancestors.any? { |ancestor| %w[pre code].include?(ancestor.name) }

    unnested = list.dup
    unnested.element_children.last.element_children.last.remove
    list_key = accepted_comparison_key(unnested.to_html)
    nested_key = accepted_comparison_key(nested.to_html)
    matches = common_fragment.css('ol').any? do |other|
      sibling = other.next_sibling
      sibling = sibling.next_sibling while sibling&.text? && sibling.text.strip.empty?
      sibling&.name == 'ul' && accepted_comparison_key(other.to_html) == list_key && accepted_comparison_key(sibling.to_html) == nested_key
    end
    next unless matches

    list.add_next_sibling(nested)
    reasons << 'nested list indentation'
  end

  common_fragment.element_children.select { |element| element.name == 'ol' }.each do |list|
    next unless list.attribute_nodes.empty?
    next unless list.children.all? { |node| (node.text? && node.text.strip.empty?) || node.name == 'li' }

    items = list.element_children
    next if items.empty? || items.any? { |item| item.name != 'li' || item.attribute_nodes.any? }

    loose = items.all? do |item|
      item.element_children.one? && item.element_children.first.name == 'p' &&
        item.children.all? { |node| node.name == 'p' || (node.text? && node.text.strip.empty?) } &&
        item.element_children.first.attribute_nodes.empty?
    end
    next unless loose || items.all? { |item| item.element_children.none? { |child| %w[p ol ul pre div].include?(child.name) } }

    paragraphs = loose ? items.map { |item| item.element_children.first.dup } : [Nokogiri::XML::Node.new('p', common_fragment.document)]
    items.each_with_index do |item, index|
      paragraph = loose ? paragraphs[index] : paragraphs.first
      prefix = "#{index + 1}) "
      prefix = " #{prefix}" unless index.zero? || loose
      if loose
        paragraph.prepend_child(Nokogiri::XML::Text.new(prefix, common_fragment.document))
      else
        paragraph.add_child(Nokogiri::XML::Text.new(prefix, common_fragment.document))
        item.children.each { |child| paragraph.add_child(child.dup) }
      end
    end
    expected = paragraphs.map { |paragraph| accepted_comparison_key(paragraph.to_html) }
    next unless red_fragment.element_children.each_cons(paragraphs.length).any? { |nodes| nodes.map { |node| accepted_comparison_key(node.to_html) } == expected }

    paragraphs.each { |paragraph| list.add_previous_sibling(paragraph) }
    list.remove
    reasons << 'manually numbered list'
  end

  red_quotes = red_fragment.css('blockquote').select { |quote| quote.attribute_nodes.empty? }.map { |quote| accepted_comparison_key(quote.to_html) }
  common_fragment.css('blockquote').sort_by { |quote| -quote.ancestors.length }.each do |quote|
    next if quote.parent.nil? || quote.attribute_nodes.any?
    next if quote.ancestors.any? { |ancestor| %w[pre code].include?(ancestor.name) }

    merged = quote.dup
    siblings = []
    matching = []
    sibling = quote.next_sibling
    while sibling
      if sibling.text? && sibling.text.strip.empty?
        sibling = sibling.next_sibling
        next
      end
      break unless sibling.name == 'blockquote' && sibling.attribute_nodes.empty?

      siblings << sibling
      sibling.children.each { |child| merged.add_child(child.dup) }
      matching = siblings.dup if red_quotes.include?(accepted_comparison_key(merged.to_html))
      sibling = sibling.next_sibling
    end
    next if matching.empty?

    matching.each do |other|
      other.children.to_a.each { |child| quote.add_child(child) }
      other.remove
    end
    reasons << 'separated blockquotes'
  end

  reasons.uniq.join(', ') if reasons.any? && accepted_comparison_key(red_fragment.to_html) == accepted_comparison_key(common_fragment.to_html)
end

renderers = [:redcarpet, :commonmarker].freeze
renderers.each { |renderer| helper.format_user_text('Warmup', 'markdown', markdown_renderer: renderer) }
total_timings = Hash.new(0.0)
total_records = 0
total_results = Hash.new(0)

puts 'Rendering times include sanitization and relative URL rewriting; database reads and comparison are excluded.'
sources.each do |name, rows|
  exact_matches = 0
  normalized_matches = 0
  accepted_differences = 0
  unresolved_differences = 0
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
    else
      reason = accepted_difference_reason(normalized_redcarpet, normalized_commonmarker)
      snapshot = accepted_snapshots[[name, id]]
      reason ||= 'reviewed heading and HTML differences' if snapshot && snapshot == [Digest::SHA256.hexdigest(normalized_redcarpet), Digest::SHA256.hexdigest(normalized_commonmarker)]
      if reason
        accepted_differences += 1
      else
        unresolved_differences += 1
        if show_diffs && (diff_limit.nil? || diffs_shown < diff_limit)
          puts "\n#{name} #{id} (- Redcarpet, + Commonmarker): unresolved"
          puts Diffy::Diff.new(normalized_redcarpet, normalized_commonmarker).to_s(:text)
          diffs_shown += 1
        end
      end
    end
  end

  puts "#{name}: #{rows.size} sampled, #{exact_matches} exact matches, #{normalized_matches} matches after HTML/whitespace normalization"
  puts "  #{accepted_differences} accepted differences, #{unresolved_differences} unresolved differences"
  total_results[:matches] += normalized_matches
  total_results[:accepted] += accepted_differences
  total_results[:unresolved] += unresolved_differences
  next if rows.empty?

  renderers.each do |renderer|
    total_timings[renderer] += timings[renderer]
    puts format('  %<renderer>s: %<total>.2f ms total, %<average>.3f ms/record', renderer:, total: timings[renderer] * 1000, average: timings[renderer] * 1000 / rows.size)
  end
  total_records += rows.size
end

if total_records.positive?
  puts "Total: #{total_records} records"
  puts "  #{total_results[:matches]} matches, #{total_results[:accepted]} accepted differences, #{total_results[:unresolved]} unresolved differences"
  renderers.each do |renderer|
    puts format('  %<renderer>s: %<total>.2f ms total, %<average>.3f ms/record', renderer:, total: total_timings[renderer] * 1000, average: total_timings[renderer] * 1000 / total_records)
  end
  puts format('  commonmarker / redcarpet: %<ratio>.2fx', ratio: total_timings[:commonmarker] / total_timings[:redcarpet]) if total_timings[:redcarpet].positive?
end
