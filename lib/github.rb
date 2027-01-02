class Github
  class << self
    # Turns a path segment from a webhook request to a URL segment
    def urlify_webhook_path_segment(path)
      path.split('/').map { |part| CGI.escape(part) }.join('/')
    end

    # Returns a Hash with keys of file names and values of a Hash with keys
    #
    # - commit
    # - messages
    # - urls
    def info_from_push_event(params)
      return {} if params[:commits].nil?

      repo_url = params[:repository][:html_url]
      ref = params[:ref].delete_prefix('refs/heads/')

      # Get a list of changed files and the commit info that goes with them.
      # We will keep all commit messages but only the most recent commit.
      changed_files = {}
      params[:commits].each do |c|
        changed_paths = (c[:added].to_a + c[:modified].to_a).uniq

        changed_paths.each do |m|
          changed_files[m] ||= {}
          changed_files[m][:commit] = c[:id]
          changed_files[m][:revision] = params[:after]
          changed_files[m][:previous_revision] = params[:before]
          changed_files[m][:ref] = params[:ref]
          (changed_files[m][:messages] ||= []) << c[:message]
          changed_files[m][:urls] ||= urls_for_ref(repo_url, ref, m)
        end
      end

      changed_files
    end

    def info_from_release_event(params)
      repo_url = params[:repository][:html_url]
      release_name = params[:release][:name]
      ref = params[:release][:tag_name]
      default_branch = params[:repository][:default_branch]
      assets = params[:release][:assets]

      urls = possible_sync_url_prefixes_for_repo_url(repo_url, release: true)
      sync_identifiers = Script.where((['sync_identifier LIKE ?'] * urls.count).join(' OR '), *urls.map { |url| "#{Script.sanitize_sql_like(url)}%" }).pluck(:sync_identifier)

      rv = sync_identifiers.map { |url| WebhookFilePath.from_url(file_from_root_for_url(url, repo_url)) }.index_with { |file| { messages: [release_name], urls: urls_for_ref(repo_url, ref, file, release: true) + urls_for_ref(repo_url, default_branch, file, release: true), ref: } }
      rv.each do |file, info|
        info[:asset_url] = assets.find { |asset| asset[:name] == file }&.[](:browser_download_url)
      end
    end

    def urls_for_ref(repo_url, ref, file, release: false)
      # construct the raw URLs from the provided info. This will be used to find the related scripts. Need handle spaces as %20 and +.
      urls = possible_sync_url_prefixes_for_repo_url(repo_url, release:).map do |url|
        next ["#{url}#{file.tr(' ', '+')}", "#{url}#{CGI.escape(file).tr(' ', '+').gsub('%2F', '/')}"] if url.ends_with?('latest/download/')

        [
          "#{url}#{ref}/#{file.tr(' ', '+')}",
          "#{url}#{ref}/#{CGI.escape(file).tr(' ', '+').gsub('%2F', '/')}",
          *WebhookFilePath.url_forms(file).map { |path| "#{url}#{ref}/#{path}" },
        ]
      end
      urls = urls.flatten
      (urls + urls.map { |url| url.gsub('+', '%20') }).uniq
    end

    def possible_sync_url_prefixes_for_repo_url(repo_url, release: false)
      # Raw URLs are in the format:
      # - (repository url)/raw/(branch)/(path)
      # - (repository url)/raw/refs/heads/(branch)/(path)
      # - https://raw.githubusercontent.com/(user)/(repo)/(branch)/(path)
      # - https://raw.githubusercontent.com/(user)/(repo)/refs/heads/(branch)/(path)
      # - (repository url)/releases/latest/download/(path)
      org_and_project = repo_url.split('/')[3..4].join('/')
      [
        "#{repo_url}/raw/",
        "#{repo_url}/raw/refs/heads/",
        "https://raw.githubusercontent.com/#{org_and_project}/",
        "https://raw.githubusercontent.com/#{org_and_project}/refs/heads/",
        ("https://github.com/#{org_and_project}/releases/latest/download/" if release),
      ].compact
    end

    def file_from_root_for_url(url, repo_url)
      ref_pattern = %r{\A[^/]+/}
      if url.starts_with?("#{repo_url}/raw/")
        url.sub("#{repo_url}/raw/", '').sub(ref_pattern, '')
      elsif url.starts_with?("#{repo_url}/releases/")
        url.sub("#{repo_url}/releases/", '').sub(ref_pattern, '').sub('download/', '')
      else
        url.sub("https://raw.githubusercontent.com/#{repo_url.split('/')[3..4].join('/')}/", '').sub(ref_pattern, '')
      end
    end
  end
end
