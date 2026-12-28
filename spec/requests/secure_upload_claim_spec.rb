# frozen_string_literal: true

RSpec.describe "Public uploads claimed by private messages" do
  fab!(:admin)
  fab!(:theme)
  fab!(:sender) { Fabricate(:user, trust_level: TrustLevel[1], refresh_auto_groups: true) }
  fab!(:recipient) { Fabricate(:user, trust_level: TrustLevel[1], refresh_auto_groups: true) }

  before do
    Jobs.run_immediately!
    setup_s3
    stub_s3_store
    SiteSetting.secure_uploads = true
  end

  def full_url(upload)
    url = upload.url.to_s
    url.start_with?("//") ? "https:#{url}" : url
  end

  def send_private_message_linking(upload)
    sign_in(sender)
    post "/posts.json",
         params: {
           title: "Look at this banner",
           raw: "[banner](#{full_url(upload)})",
           archetype: "private_message",
           target_recipients: recipient.username,
         }
    expect(response.status).to eq(200)
  end

  it "does not let a private message claim a theme setting upload" do
    upload =
      UploadCreator.new(file_from_fixtures("logo.png"), "banner.png", for_theme: true).create_for(
        admin.id,
      )
    ThemeSetting.create!(
      theme: theme,
      name: "banner_upload",
      data_type: ThemeSetting.types[:upload],
      value: upload.id.to_s,
    )
    upload.reload
    expect(upload.upload_references.pluck(:target_type)).to contain_exactly("ThemeSetting")
    expect(upload.secure).to eq(false)

    send_private_message_linking(upload)

    upload.reload
    aggregate_failures do
      expect(upload.access_control_post_id).to be_nil
      expect(upload.secure).to eq(false)
    end
  end
end
