# frozen_string_literal: true

describe "Admin search" do
  fab!(:current_user, :admin)
  let(:command_center) { PageObjects::Modals::CommandCenter.new }

  before { sign_in(current_user) }

  def open_admin_search
    visit "/admin"
    expect(page).to have_css(".admin-home")
    send_keys([SystemHelpers::PLATFORM_KEY_MODIFIER, "/"])
    expect(command_center).to be_open
  end

  it "finds settings, reports, features, themes and components with the keyboard shortcut" do
    theme = Fabricate(:theme, name: "Discourse Invincible Theme")
    component = Fabricate(:theme, name: "Discourse Redacted", component: true)

    open_admin_search

    command_center.fill_query("min_topic_title")
    expect(command_center).to have_item("admin:setting:min_topic_title_length")

    command_center.fill_query("mau")
    expect(command_center).to have_item("admin:report:dau_by_mau")

    command_center.fill_query("permalinks")
    expect(command_center).to have_item("admin:feature:advanced/tracking-and-seo/permalinks")

    command_center.fill_query("invincible")
    expect(command_center).to have_item("admin:theme:#{theme.id}")

    command_center.fill_query("redacted")
    expect(command_center).to have_item("admin:component:#{component.id}")
  end

  it "opens with Cmd/Ctrl+K, as from Home's search box" do
    visit "/admin/features/badges/badges"
    expect(page).to have_css(".admin-badge-groupings")
    send_keys([SystemHelpers::PLATFORM_KEY_MODIFIER, "k"])
    expect(command_center).to be_open
    expect(page).to have_css(".command-center__scope-label", text: "Admin")
  end

  it "opens a setting in All settings" do
    open_admin_search

    command_center.fill_query("enable discourse connect")
    find(".command-center-modal [data-command-id='admin:setting:enable_discourse_connect']").click

    expect(page).to have_current_path("/admin/all-settings?filter=enable_discourse_connect")
  end

  it "sends today's search page to All settings" do
    visit "/admin/search?filter=min_topic_title"

    expect(page).to have_current_path("/admin/all-settings?filter=min_topic_title")
  end
end
