# frozen_string_literal: true

RSpec.describe "Translated Chat setting options" do
  fab!(:admin)

  it "shows translated options and defaults for the preferred index and archive status" do
    sign_in(admin)
    visit("/admin/plugins/chat/settings")

    index_option = ->(value) do
      I18n.t("admin_js.admin.site_settings.chat_preferred_index.#{value}")
    end
    status_option = ->(value) do
      I18n.t("admin_js.admin.site_settings.chat_archive_destination_topic_status.#{value}")
    end

    within("[data-setting='chat_preferred_index'] .form-kit.--horizontal") do
      expect(page).to have_select(
        "Chat preferred index",
        options: %w[channels direct_messages my_threads].map(&index_option),
        selected: index_option.call("channels"),
      )
    end
    expect(page).to have_select(
      "Chat archive destination topic status",
      options: %w[archived open closed].map(&status_option),
      selected: status_option.call("archived"),
    )
  end
end
