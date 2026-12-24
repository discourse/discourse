# frozen_string_literal: true

describe "Admin All settings, new navigation" do
  fab!(:admin)

  before do
    SiteSetting.admin_new_navigation = true
    sign_in(admin)
  end

  it "keeps the open group's title below its section's while its settings scroll" do
    visit "/admin/all-settings"
    toggle = find("[data-group='discussion'] .admin-all-settings__group-toggle")
    toggle.click
    expect(page).to have_css("[data-group='discussion'] .row.setting")

    group_top = <<~JS.strip
      document.querySelector("[data-group='discussion']").getBoundingClientRect().top
    JS
    page.execute_script("window.scrollBy(0, #{group_top} + 1500)")
    wait_for_browser_condition(<<~JS)
      (() => {
        const rect = (element) => element.getBoundingClientRect();
        const group = document.querySelector("[data-group='discussion']");
        const section = group.closest(".admin-all-settings__section").querySelector("h2");
        const title = group.querySelector(".admin-all-settings__group-toggle");
        const header = document.querySelector(".d-header");
        return (
          rect(group).top < 0 &&
          Math.abs(rect(section).top - rect(header).bottom) <= 1 &&
          Math.abs(rect(title).top - rect(section).bottom) <= 1
        );
      })()
    JS

    # Closing it from there goes back to where the group starts.
    toggle.click
    expect(page).to have_no_css("[data-group='discussion'] .row.setting")
    expect(page.evaluate_script(group_top)).to be > 0
  end
end
