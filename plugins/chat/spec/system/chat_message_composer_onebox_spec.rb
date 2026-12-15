# frozen_string_literal: true

RSpec.describe "Chat message oneboxes in the topic composer" do
  include_context "with prosemirror editor"

  fab!(:source_group, :group)
  fab!(:source_channel) { Fabricate(:private_category_channel, group: source_group) }
  fab!(:source_message) { Fabricate(:chat_message, chat_channel: source_channel) }

  before do
    SiteSetting.login_required = true
    SiteSetting.chat_enabled = true
    SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone]
    source_group.add(current_user)
  end

  it "previews a pasted message link and keeps the URL in the draft" do
    url = source_message.full_url
    cdp.allow_clipboard
    open_composer
    cdp.copy_paste(url)
    page.send_keys(:enter)

    expect(rich).to have_css(".onebox-wrapper .chat-transcript", text: source_message.message)

    composer.toggle_rich_editor

    expect(composer).to have_value(url)
  end
end
