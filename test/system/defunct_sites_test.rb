require 'application_system_test_case'

class DefunctSitesTest < ApplicationSystemTestCase
  teardown do
    page.current_window.resize_to(*@original_window_size) if @original_window_size
  end

  test 'review controls stay on the domain line on a narrow screen' do
    site = DefunctSite.create!(domain: "#{'a' * 60}.com", suggester: users(:one))
    login_as(users(:admin), scope: :user)
    @original_window_size = page.current_window.size
    page.current_window.resize_to(375, 800)
    visit defunct_sites_path(locale: :en)

    within "#defunct_site_#{site.id} .defunct-site-heading" do
      assert_button 'Accept'
      assert_button 'Reject'
    end
    geometry = page.evaluate_script(<<~JS)
      (() => {
        const row = document.querySelector('#defunct_site_#{site.id} .defunct-site-heading');
        const rectangles = [...row.querySelectorAll('strong, button[type="submit"], input[type="submit"]')].map(element => {
          const rect = element.getBoundingClientRect();
          return { top: rect.top, bottom: rect.bottom };
        });
        return { rectangles, width: row.clientWidth, scrollWidth: row.scrollWidth };
      })()
    JS
    assert_equal 3, geometry['rectangles'].length
    assert_operator geometry['rectangles'].pluck('top').max, :<, geometry['rectangles'].pluck('bottom').min
    assert_operator geometry['scrollWidth'], :>, geometry['width']
  end
end
