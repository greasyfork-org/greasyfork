class Gitlab
  class << self
    def info_from_push_event(params)
      return {} if params[:commits].nil?

      repo_url = params[:repository][:git_http_url].delete_suffix('.git')
      ref = params[:ref]
      project_id = params[:project][:id]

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
          changed_files[m][:ref] = ref
          (changed_files[m][:messages] ||= []) << c[:message]
          changed_files[m][:urls] ||= urls_for_ref(repo_url, ref, m, project_id)
        end
      end

      changed_files
    end

    def info_from_release_event(params)
      repo_url = params[:project][:git_http_url].delete_suffix('.git')
      release_name = params[:name]
      ref = params[:tag]
      default_branch = params[:project][:default_branch]
      project_id = params[:project][:id]

      sync_identifiers = Script.where('sync_identifier LIKE ?', "#{Script.sanitize_sql_like(repo_url)}%").pluck(:sync_identifier)
      sync_identifiers.map { |url| WebhookFilePath.from_url(file_from_root_for_url(url, repo_url)) }.index_with { |file| { messages: [release_name], urls: urls_for_ref(repo_url, ref, file, project_id) + urls_for_ref(repo_url, default_branch, file, project_id), ref: } }
    end

    def urls_for_ref(repo_url, ref, file, project_id)
      branch = ref.split('/').last
      raw_urls = WebhookFilePath.url_forms(file).flat_map do |path|
        ["#{repo_url}/raw/#{branch}/#{path}", "#{repo_url}/-/raw/#{branch}/#{path}"]
      end
      [
        *raw_urls,
        { prefix: "https://gitlab.com/api/v4/projects/#{project_id}/repository/files/#{file}/raw?ref=#{branch}" },
        # The files API only serves a URL-encoded path, so anything in a
        # subdirectory is stored with %2F separators and won't match the form above.
        { prefix: "https://gitlab.com/api/v4/projects/#{project_id}/repository/files/#{ERB::Util.url_encode(file)}/raw?ref=#{branch}" },
      ].uniq
    end

    def file_from_root_for_url(url, repo_url)
      ref_pattern = %r{\A[^/]+/}
      url.sub(repo_url, '').sub('/-', '').sub('/raw/', '').sub(ref_pattern, '')
    end
  end
end
