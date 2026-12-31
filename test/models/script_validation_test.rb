require 'test_helper'

class ScriptValidationTest < ActiveSupport::TestCase
  def get_script_with_code(code)
    script = valid_script
    sv = script.script_versions.first
    script.script_versions.first.code = code
    sv.calculate_all
    script.apply_from_script_version(sv)
    script
  end

  test 'script fixtures have valid required children' do
    Script.find_each do |script|
      assert script.valid?, "#{script.default_name}: #{script.errors.full_messages.join(', ')}"
      assert script.authors.exists?, "#{script.default_name} has no author"
      assert script.script_versions.exists?, "#{script.default_name} has no script version"
      assert script.localized_names.exists?, "#{script.default_name} has no localized name"
      assert script.localized_descriptions.exists?, "#{script.default_name} has no localized description"
    end
  end

  test 'library name may match a non-library script' do
    library = scripts(:library)
    scripts(:one).update_columns(default_name: library.name)
    scripts(:unlisted).update_columns(default_name: library.name)

    assert library.valid?, library.errors.full_messages
  end

  test 'library name cannot match another library' do
    library = valid_script
    library.script_type = :library
    library.default_localized_attribute_for('name').attribute_value = scripts(:library).name

    assert_not library.valid?
    assert library.errors.added?(:name, :taken)
  end

  test 'name length' do
    script = get_script_with_code(<<~JS)
      // ==UserScript==
      // @name		#{'1' * 600}
      // @description		description
      // @version 1.0
      // @namespace http://greasyfork.local/users/1
      // @include *
      // @license MIT
      // ==/UserScript==
      foo.baz();
    JS
    assert_operator script.name.length, :>, 500
    assert_not script.valid?
    assert_equal(1, script.errors.to_a.length, script.errors.full_messages)
    assert_includes script.errors.full_messages.first, '@name', script.errors.full_messages
  end

  test 'description length' do
    script = get_script_with_code(<<~JS)
      // ==UserScript==
      // @name		A Test!
      // @description		#{'1' * 600}
      // @version 1.0
      // @namespace http://greasyfork.local/users/1
      // @include *
      // @license MIT
      // ==/UserScript==
      foo.baz();
    JS
    assert_operator script.description.length, :>, 500
    assert_not script.valid?
    assert_equal(1, script.errors.to_a.length, script.errors.full_messages)
    assert_includes script.errors.full_messages.first, '@description', script.errors.full_messages
  end

  test 'additional info length' do
    script = valid_script
    sv = script.script_versions.first
    sv.localized_attributes.build(attribute_key: 'additional_info', attribute_value: '1' * 60_000, locale: Locale.english, value_markup: 'html')
    sv.calculate_all
    script.apply_from_script_version(sv)
    assert_not script.valid?
    assert_equal(1, script.errors.to_a.length, script.errors.full_messages)
    assert_includes script.errors.full_messages.first, 'Additional info', script.errors.full_messages
  end

  test 'localized additional info without a name in that locale' do
    script = valid_script
    sv = script.script_versions.first
    sv.localized_attributes.build(attribute_key: 'additional_info', attribute_value: 'ouin', locale: locales(:french), value_markup: 'html')
    sv.calculate_all
    script.apply_from_script_version(sv)
    assert_not sv.valid?
    assert_equal(1, sv.errors.to_a.length, sv.errors.full_messages)
    assert_includes sv.errors.full_messages.first, 'Additional info was specified', sv.errors.full_messages
  end

  test 'localized additional info locale repeated' do
    script = valid_script
    sv = script.script_versions.first
    sv.localized_attributes.build(attribute_key: 'additional_info', attribute_value: 'ouin', locale: Locale.english, value_markup: 'html')
    sv.localized_attributes.build(attribute_key: 'additional_info', attribute_value: 'ouin', locale: Locale.english, value_markup: 'html')
    sv.calculate_all
    script.apply_from_script_version(sv)
    assert_not sv.valid?
    assert_equal(1, sv.errors.to_a.length, sv.errors.full_messages)
    assert_includes sv.errors.full_messages.first, 'Provide only one additional info', sv.errors.full_messages
  end
end
