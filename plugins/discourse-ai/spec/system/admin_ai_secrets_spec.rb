# frozen_string_literal: true

RSpec.describe "Admin AI credentials" do
  fab!(:admin)

  let(:form) { PageObjects::Components::FormKit.new(".ai-secret-editor") }
  let(:dialog) { PageObjects::Components::Dialog.new }
  let(:toasts) { PageObjects::Components::Toasts.new }

  before do
    enable_current_plugin
    sign_in(admin)
  end

  # parity: plugin-ai.secrets.list
  # parity: plugin-ai.secrets.new
  # parity: plugin-ai.secrets.edit
  # parity: plugin-ai.secrets.delete
  it "creates, renames, and deletes an unused credential" do
    visit "/admin/plugins/discourse-ai/ai-secrets"
    find(".ai-secret-list-editor__empty-new-btn").click

    form.field("name").fill_in("Provider key")
    form.field("secret").fill_in("sk-123")
    form.submit

    row = find(".ai-secret-list__row", text: "Provider key")
    expect(row).to have_css(".ai-secret-list__usage-none")
    secret = AiSecret.find_by(name: "Provider key")
    expect(secret.secret).to eq("sk-123")

    row.find(".ai-secret-list__edit-button").click
    form.field("name").fill_in("Renamed key")
    form.submit
    expect(toasts).to have_success(I18n.t("js.discourse_ai.secrets.saved"))
    expect(secret.reload.name).to eq("Renamed key")
    expect(secret.secret).to eq("sk-123")

    find(".ai-secret-editor .btn-danger").click
    dialog.click_yes

    expect(page).to have_css(".ai-secret-list-editor__new-btn")
    expect(AiSecret.exists?(secret.id)).to eq(false)
  end
end
