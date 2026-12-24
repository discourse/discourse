# frozen_string_literal: true

RSpec.describe "theme edits restricted by a plugin" do
  fab!(:admin)
  fab!(:theme)
  fab!(:locked_theme) { Fabricate(:theme, name: "Locked theme") }
  fab!(:locked_component) { Fabricate(:theme, name: "Locked component", component: true) }
  let(:repo) { setup_git_repo("about.json" => { name: "discourse-branch-header" }.to_json) }

  let(:repo_url) do
    MockGitImporter.register("https://github.com/discourse/discourse-brand-header.git", repo)
  end

  around(:each) { |group| MockGitImporter.with_mock { group.run } }

  let(:plugin) { Plugin::Instance.new }
  let(:modifier) do
    proc do |allowed, _guardian, target|
      allowed && [locked_theme.id, locked_component.id].exclude?(target.id)
    end
  end

  before do
    sign_in(admin)
    plugin.register_modifier(:user_guardian_can_edit_theme, &modifier)
  end

  after do
    DiscoursePluginRegistry.unregister_modifier(plugin, :user_guardian_can_edit_theme, &modifier)
  end

  it "blocks changes to a restricted theme" do
    put "/admin/themes/#{locked_theme.id}.json", params: { theme: { name: "Renamed" } }
    expect(response.status).to eq(403)

    put "/admin/themes/#{locked_theme.id}/setting.json", params: { name: "bg", value: "green" }
    expect(response.status).to eq(403)

    put "/admin/themes/#{locked_theme.id}/site-setting.json",
        params: {
          name: "enable_welcome_banner",
          value: false,
        }
    expect(response.status).to eq(403)

    put "/admin/themes/#{locked_theme.id}/source.json", params: { remote_url: repo_url }
    expect(response.status).to eq(403)

    expect(locked_theme.reload.name).to eq("Locked theme")
    expect(locked_theme.theme_site_settings).to be_empty
  end

  it "blocks deleting a restricted theme" do
    delete "/admin/themes/#{locked_theme.id}.json"
    expect(response.status).to eq(403)

    delete "/admin/themes/bulk_destroy.json", params: { theme_ids: [theme.id, locked_theme.id] }
    expect(response.status).to eq(403)

    expect(Theme.where(id: [theme.id, locked_theme.id]).count).to eq(2)
  end

  it "blocks dropping a restricted theme's relations by switching or deleting the other side" do
    component = Fabricate(:theme, component: true)
    locked_theme.add_relative_theme!(:child, component)

    put "/admin/themes/#{component.id}.json", params: { theme: { component: false } }
    expect(response.status).to eq(403)

    delete "/admin/themes/#{component.id}.json"
    expect(response.status).to eq(403)

    delete "/admin/themes/bulk_destroy.json", params: { theme_ids: [component.id] }
    expect(response.status).to eq(403)

    theme.add_relative_theme!(:child, locked_component)
    put "/admin/themes/#{theme.id}.json", params: { theme: { component: true } }
    expect(response.status).to eq(403)

    expect(component.reload).to be_component
    expect(locked_theme.reload.child_theme_ids).to eq([component.id])
    expect(theme.reload.child_theme_ids).to eq([locked_component.id])
  end
end
