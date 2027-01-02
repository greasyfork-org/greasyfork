require 'test_helper'
require 'git'
require 'script_importer/base_script_importer'

class GitlabWebhookTest < ActionDispatch::IntegrationTest
  CHANGE_BODY = <<~'JSON'.freeze
    {
        "object_kind": "push",
        "event_name": "push",
        "before": "45fb6ce041fa90723b596d5cf9377b84fd447634",
        "after": "1489b5cc37a6bf1f28c33cf25bf2d2dd2965d56d",
        "ref": "refs/heads/master",
        "checkout_sha": "1489b5cc37a6bf1f28c33cf25bf2d2dd2965d56d",
        "message": null,
        "user_id": 2557057,
        "user_name": "Jason Barnabe",
        "user_username": "jason.barnabe",
        "user_email": "jason.barnabe@gmail.com",
        "user_avatar": "https://secure.gravatar.com/avatar/9385da4a3618cdc385bd49fe3d951b78?s=80&d=identicon",
        "project_id": 9515242,
        "project": {
            "id": 9515242,
            "name": "glwebhookstest",
            "description": "",
            "web_url": "https://gitlab.com/jason.barnabe/glwebhookstest",
            "avatar_url": null,
            "git_ssh_url": "git@gitlab.com:jason.barnabe/glwebhookstest.git",
            "git_http_url": "https://gitlab.com/jason.barnabe/glwebhookstest.git",
            "namespace": "jason.barnabe",
            "visibility_level": 20,
            "path_with_namespace": "jason.barnabe/glwebhookstest",
            "default_branch": "master",
            "ci_config_path": null,
            "homepage": "https://gitlab.com/jason.barnabe/glwebhookstest",
            "url": "git@gitlab.com:jason.barnabe/glwebhookstest.git",
            "ssh_url": "git@gitlab.com:jason.barnabe/glwebhookstest.git",
            "http_url": "https://gitlab.com/jason.barnabe/glwebhookstest.git"
        },
        "commits": [
            {
                "id": "1489b5cc37a6bf1f28c33cf25bf2d2dd2965d56d",
                "message": "Webhook test\n",
                "timestamp": "2018-11-20T18:40:23Z",
                "url": "https://gitlab.com/jason.barnabe/glwebhookstest/commit/1489b5cc37a6bf1f28c33cf25bf2d2dd2965d56d",
                "author": {
                    "name": "Jason Barnabe",
                    "email": "jason.barnabe@gmail.com"
                },
                "added": [],
                "modified": [
                    "test.user.js"
                ],
                "removed": []
            }
        ],
        "total_commits_count": 1,
        "repository": {
            "name": "glwebhookstest",
            "url": "git@gitlab.com:jason.barnabe/glwebhookstest.git",
            "description": "",
            "homepage": "https://gitlab.com/jason.barnabe/glwebhookstest",
            "git_http_url": "https://gitlab.com/jason.barnabe/glwebhookstest.git",
            "git_ssh_url": "git@gitlab.com:jason.barnabe/glwebhookstest.git",
            "visibility_level": 20
        }
    }
  JSON

  RELEASE_BODY = <<~JSON.freeze
    {
        "id": 2608554,
        "created_at": "2021-03-23 02:39:16 UTC",
        "description": "",
        "name": "v0.0.1",
        "released_at": "2021-03-23 02:39:16 UTC",
        "tag": "v0.0.1",
        "object_kind": "release",
        "project": {
            "id": 9515242,
            "name": "glwebhookstest",
            "description": "",
            "web_url": "https://gitlab.com/jason.barnabe/glwebhookstest",
            "avatar_url": null,
            "git_ssh_url": "git@gitlab.com:jason.barnabe/glwebhookstest.git",
            "git_http_url": "https://gitlab.com/jason.barnabe/glwebhookstest.git",
            "namespace": "Jason Barnabe",
            "visibility_level": 20,
            "path_with_namespace": "jason.barnabe/glwebhookstest",
            "default_branch": "master",
            "ci_config_path": null,
            "homepage": "https://gitlab.com/jason.barnabe/glwebhookstest",
            "url": "git@gitlab.com:jason.barnabe/glwebhookstest.git",
            "ssh_url": "git@gitlab.com:jason.barnabe/glwebhookstest.git",
            "http_url": "https://gitlab.com/jason.barnabe/glwebhookstest.git"
        },
        "url": "https://gitlab.com/jason.barnabe/glwebhookstest/-/releases/v0.0.1",
        "action": "create",
        "assets": {
            "count": 4,
            "links": [],
            "sources": [
                {
                    "format": "zip",
                    "url": "https://gitlab.com/jason.barnabe/glwebhookstest/-/archive/v0.0.1/glwebhookstest-v0.0.1.zip"
                },
                {
                    "format": "tar.gz",
                    "url": "https://gitlab.com/jason.barnabe/glwebhookstest/-/archive/v0.0.1/glwebhookstest-v0.0.1.tar.gz"
                },
                {
                    "format": "tar.bz2",
                    "url": "https://gitlab.com/jason.barnabe/glwebhookstest/-/archive/v0.0.1/glwebhookstest-v0.0.1.tar.bz2"
                },
                {
                    "format": "tar",
                    "url": "https://gitlab.com/jason.barnabe/glwebhookstest/-/archive/v0.0.1/glwebhookstest-v0.0.1.tar"
                }
            ]
        },
        "commit": {
            "id": "64bd28f57a4853026a5a128ac446a8252bef4f7d",
            "message": "Update test.user.js",
            "title": "Update test.user.js",
            "timestamp": "2021-03-23T02:22:03+00:00",
            "url": "https://gitlab.com/jason.barnabe/glwebhookstest/-/commit/64bd28f57a4853026a5a128ac446a8252bef4f7d",
            "author": {
                "name": "Jason Barnabe",
                "email": "jason.barnabe@gmail.com"
            }
        }
    }
  JSON

  PRIVATE_PUSH_BODY = <<~JSON.freeze
    {
    "object_kind": "push",
    "event_name": "push",
    "before": "c07b16267070314ee1da3d77f24c727378614125",
    "after": "ea6c525a17d2c6f23ebd36b2acfbfb1eb7b36cd1",
    "ref": "refs/heads/main",
    "ref_protected": true,
    "checkout_sha": "ea6c525a17d2c6f23ebd36b2acfbfb1eb7b36cd1",
    "message": null,
    "user_id": 123456,
    "user_name": "MY NAME",
    "user_username": "430i",
    "user_email": "",
    "user_avatar": "https://secure.gravatar.com/avatar/d1a4df204cd9d900bd92207459885b9d?s=80&d=identicon",
    "project_id": 456789,
    "project": {
    "id": 456789,
    "name": "repository",
    "description": "",
    "web_url": "https://gitlab.com/username-or-group/repository",
    "avatar_url": null,
    "git_ssh_url": "git@gitlab.com:username-or-group/repository.git",
    "git_http_url": "https://gitlab.com/username-or-group/repository.git",
    "namespace": "namespace",
    "visibility_level": 0,
    "path_with_namespace": "username-or-group/repository",
    "default_branch": "main",
    "ci_config_path": "",
    "homepage": "https://gitlab.com/username-or-group/repository",
    "url": "git@gitlab.com:username-or-group/repository.git",
    "ssh_url": "git@gitlab.com:username-or-group/repository.git",
    "http_url": "https://gitlab.com/username-or-group/repository.git"
    },
    "commits": [
    {
    "id": "ea6c525a17d2c6f23ebd36b2acfbfb1eb7b36cd1",
    "message": "debug: update\\n",
    "title": "debug: update",
    "timestamp": "2024-01-06T00:43:53+01:00",
    "url": "https://gitlab.com/username-or-group/repository/-/commit/ea6c525a17d2c6f23ebd36b2acfbfb1eb7b36cd1",
    "author": {
    "name": "MY NAME",
    "email": "[REDACTED]"
    },
    "added": [
    "script.user.js"
    ],
    "removed": [

    ]
    }
    ],
    "total_commits_count": 1,
    "push_options": {
    },
    "repository": {
    "name": "repository",
    "url": "git@gitlab.com:username-or-group/repository.git",
    "description": "",
    "homepage": "https://gitlab.com/username-or-group/repository",
    "git_http_url": "https://gitlab.com/username-or-group/repository.git",
    "git_ssh_url": "git@gitlab.com:username-or-group/repository.git",
    "visibility_level": 0
    }
    }
  JSON

  def push_webhook_request(user, secret: nil, body: CHANGE_BODY)
    post user_webhook_url(user_id: user.id),
         headers: { 'Content-Type' => 'application/json', 'X-Gitlab-Event' => 'Push Hook', 'X-Gitlab-Token' => secret || user.webhook_secret, 'Connection' => 'close', 'Host' => 'greasyfork.org', 'X-Forwarded-Proto' => 'https', 'X-Forwarded-For' => '35.231.231.98' },
         params: body
  end

  def release_webhook_request(user, secret: nil)
    post user_webhook_url(user_id: user.id),
         headers: { 'Content-Type' => 'application/json', 'X-Gitlab-Event' => 'Release Hook', 'X-Gitlab-Token' => secret || user.webhook_secret, 'Connection' => 'close', 'Host' => 'greasyfork.org', 'X-Forwarded-Proto' => 'https', 'X-Forwarded-For' => '35.231.231.98' },
         params: RELEASE_BODY
  end

  def test_webook_no_secret_match
    user = users(:one)
    push_webhook_request(user, secret: 'abc123')
    assert_equal '403', response.code
  end

  def test_webhook_unsupported_event
    user = users(:one)
    body = '{"object_kind":"tag_push","event_name":"tag_push","before":"0000000000000000000000000000000000000000","after":"1489b5cc37a6bf1f28c33cf25bf2d2dd2965d56d","ref":"refs/tags/v1.0.0","checkout_sha":"1489b5cc37a6bf1f28c33cf25bf2d2dd2965d56d","project":{"id":9515242,"git_http_url":"https://gitlab.com/jason.barnabe/glwebhookstest.git"},"repository":{"git_http_url":"https://gitlab.com/jason.barnabe/glwebhookstest.git"}}'
    post user_webhook_url(user_id: user.id),
         headers: { 'Content-Type' => 'application/json', 'X-Gitlab-Event' => 'Tag Push Hook', 'X-Gitlab-Token' => user.webhook_secret },
         params: body
    assert_equal '406', response.code
  end

  def test_webhook_release_delete
    body = RELEASE_BODY.sub('"action": "create"', '"action": "delete"')
    user = users(:one)
    post user_webhook_url(user_id: user.id),
         headers: { 'Content-Type' => 'application/json', 'X-Gitlab-Event' => 'Release Hook', 'X-Gitlab-Token' => user.webhook_secret },
         params: body
    assert_equal '200', response.code
    assert_equal({ 'message' => 'Nothing to do on action delete.' }, response.parsed_body)
  end

  def test_webook_no_script_match
    user = users(:one)
    Script.find_by(sync_identifier: 'https://github.com/JasonBarnabe/webhooktest/raw/master/test.user.js').update!(sync_identifier: nil)
    push_webhook_request(user)
    assert_equal '200', response.code
    assert_equal({ 'updated_scripts' => [], 'updated_failed' => [], 'message' => 'No scripts found.' }, response.parsed_body)
  end

  def test_webhook_push_with_no_commits
    body = '{"object_kind":"push","ref":"refs/heads/master","before":"0000000000000000000000000000000000000000","after":"1489b5cc37a6bf1f28c33cf25bf2d2dd2965d56d","commits":[],"project":{"id":9515242,"git_http_url":"https://gitlab.com/jason.barnabe/glwebhookstest.git"},"repository":{"git_http_url":"https://gitlab.com/jason.barnabe/glwebhookstest.git"}}'
    push_webhook_request(users(:one), body:)
    assert_equal '200', response.code
  end

  def test_webhook_change
    script = Script.find_by(sync_identifier: 'https://github.com/JasonBarnabe/webhooktest/raw/master/test.user.js')
    script.update!(sync_identifier: 'https://gitlab.com/jason.barnabe/glwebhookstest/raw/master/test.user.js')
    Git.expects(:get_contents).with('https://gitlab.com/jason.barnabe/glwebhookstest.git', { 'test.user.js' => '1489b5cc37a6bf1f28c33cf25bf2d2dd2965d56d' }).yields('test.user.js', 'abc123', script.newest_saved_script_version.rewritten_code)
    user = users(:one)
    push_webhook_request(user)
    assert_equal '200', response.code
    assert_equal({ 'updated_scripts' => ["https://greasyfork.org/en/scripts/#{script.reload.to_param}"], 'updated_failed' => [] }, response.parsed_body)
  end

  def test_webhook_change_encoded_filename
    script = Script.find_by(sync_identifier: 'https://github.com/JasonBarnabe/webhooktest/raw/master/test.user.js')
    script.update!(sync_identifier: 'https://gitlab.com/jason.barnabe/glwebhookstest/-/raw/master/%E8%84%9A%E6%9C%AC/My%20Script+(beta).user.js')
    Git.expects(:get_contents).with('https://gitlab.com/jason.barnabe/glwebhookstest.git', { '脚本/My Script+(beta).user.js' => '1489b5cc37a6bf1f28c33cf25bf2d2dd2965d56d' }).yields('脚本/My Script+(beta).user.js', 'abc123', script.newest_saved_script_version.rewritten_code)
    user = users(:one)
    push_webhook_request(user, body: CHANGE_BODY.sub('test.user.js', '脚本/My Script+(beta).user.js'))
    assert_equal '200', response.code
    assert_equal({ 'updated_scripts' => ["https://greasyfork.org/en/scripts/#{script.reload.to_param}"], 'updated_failed' => [] }, response.parsed_body)
  end

  def test_webhook_release_encoded_filename
    script = Script.find_by(sync_identifier: 'https://github.com/JasonBarnabe/webhooktest/raw/master/test.user.js')
    script.update!(sync_identifier: 'https://gitlab.com/jason.barnabe/glwebhookstest/-/raw/master/%E8%84%9A%E6%9C%AC/My%20Script+(beta).user.js')
    Git.expects(:get_contents).with('https://gitlab.com/jason.barnabe/glwebhookstest.git', { '脚本/My Script+(beta).user.js' => 'v0.0.1' }).yields('脚本/My Script+(beta).user.js', 'abc123', script.newest_saved_script_version.rewritten_code)
    user = users(:one)
    release_webhook_request(user)
    assert_equal '200', response.code
    assert_equal({ 'updated_scripts' => ["https://greasyfork.org/en/scripts/#{script.reload.to_param}"], 'updated_failed' => [] }, response.parsed_body)
  end

  def test_webhook_release
    script = Script.find_by(sync_identifier: 'https://github.com/JasonBarnabe/webhooktest/raw/master/test.user.js')
    script.update!(sync_identifier: 'https://gitlab.com/jason.barnabe/glwebhookstest/raw/master/test.user.js')
    Git.expects(:get_contents).with('https://gitlab.com/jason.barnabe/glwebhookstest.git', { 'test.user.js' => 'v0.0.1' }).yields('test.user.js', 'abc123', script.newest_saved_script_version.rewritten_code)
    user = users(:one)
    release_webhook_request(user)
    assert_equal '200', response.code
    assert_equal({ 'updated_scripts' => ["https://greasyfork.org/en/scripts/#{script.reload.to_param}"], 'updated_failed' => [] }, response.parsed_body)
  end

  def test_webhook_to_private_url
    json = PRIVATE_PUSH_BODY

    script = Script.find_by(sync_identifier: 'https://github.com/JasonBarnabe/webhooktest/raw/master/test.user.js')
    script.update!(sync_identifier: 'https://gitlab.com/api/v4/projects/456789/repository/files/script.user.js/raw?ref=main&private_token=glpat-XXXX')
    ScriptImporter::BaseScriptImporter.expects(:download).with(script.sync_identifier).returns(script.newest_saved_script_version.rewritten_code)
    user = users(:one)
    push_webhook_request(user, body: json)
    assert_equal '200', response.code
    assert_equal({ 'updated_scripts' => ["https://greasyfork.org/en/scripts/#{script.reload.to_param}"], 'updated_failed' => [] }, response.parsed_body)
  end

  # A private repo's sync URL must use the API, which only serves a URL-encoded
  # file path - so a script in a subdirectory is stored with %2F separators.
  def test_webhook_to_private_url_in_subdirectory
    json = PRIVATE_PUSH_BODY.sub('"script.user.js"', '"scripts/script.user.js"')

    script = Script.find_by(sync_identifier: 'https://github.com/JasonBarnabe/webhooktest/raw/master/test.user.js')
    script.update!(sync_identifier: 'https://gitlab.com/api/v4/projects/456789/repository/files/scripts%2Fscript.user.js/raw?ref=main&private_token=glpat-XXXX')
    ScriptImporter::BaseScriptImporter.expects(:download).with(script.sync_identifier).returns(script.newest_saved_script_version.rewritten_code)
    user = users(:one)
    push_webhook_request(user, body: json)
    assert_equal '200', response.code
    assert_equal({ 'updated_scripts' => ["https://greasyfork.org/en/scripts/#{script.reload.to_param}"], 'updated_failed' => [] }, response.parsed_body)
  end

  # Additional info has its own sync identifier, and a changed file can match only
  # that - the contents still have to come from the URL rather than a clone.
  def test_webhook_to_private_url_additional_info
    json = PRIVATE_PUSH_BODY.sub('"script.user.js"', '"script.md"')

    script = scripts(:webhook_sync)
    additional_info = LocalizedScriptAttribute.create!(
      script:, attribute_key: 'additional_info', attribute_value: 'Old text', attribute_default: true,
      locale: locales(:english), value_markup: 'markdown',
      sync_identifier: 'https://gitlab.com/api/v4/projects/456789/repository/files/script.md/raw?ref=main&private_token=glpat-XXXX'
    )
    ScriptImporter::BaseScriptImporter.expects(:download).with(additional_info.sync_identifier).returns('New text')
    user = users(:one)
    push_webhook_request(user, body: json)
    assert_equal '200', response.code
    assert_equal({ 'updated_scripts' => ["https://greasyfork.org/en/scripts/#{script.reload.to_param}"], 'updated_failed' => [] }, response.parsed_body)
    assert_equal 'New text', additional_info.reload.attribute_value
  end
end
