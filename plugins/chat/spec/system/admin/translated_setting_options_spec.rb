# frozen_string_literal: true

RSpec.describe "Translated Chat setting options" do
  with_select_controls(false)

  fab!(:admin)

  it "shows translated options and defaults for the preferred index and archive status" do
    sign_in(admin)
    visit("/admin/features/chat/advanced")

    expect(page).to have_select(
      "chat_preferred_index",
      options: ["Channels", "Direct messages", "My threads"],
      selected: "Channels",
    )
    expect(page).to have_select(
      "chat_archive_destination_topic_status",
      options: %w[Archived Open Closed],
      selected: "Archived",
    )
  end
end
