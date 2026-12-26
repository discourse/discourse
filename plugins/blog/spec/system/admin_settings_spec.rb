# frozen_string_literal: true

RSpec.describe "Blog admin settings" do
  fab!(:admin)

  before do
    enable_blog!(custom_domain: false)
    sign_in(admin)
  end

  # parity: plugin-blog.settings
  it "lists the plugin's site settings on its Settings tab" do
    visit("/admin/plugins/blog/settings")

    expect(PageObjects::Pages::AdminSiteSettings.new).to have_setting("blog_contributor_groups")
  end
end
