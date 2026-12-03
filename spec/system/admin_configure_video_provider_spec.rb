# frozen_string_literal: true

RSpec.describe "Admin configuring a video provider" do
  fab!(:admin)

  let(:provider_form) { PageObjects::Pages::AdminVideoProviderForm.new }
  let(:toasts) { PageObjects::Components::Toasts.new }

  before { sign_in(admin) }

  it "lets an admin add a provider and find their choices again when editing it" do
    provider_form.visit_new
    provider_form.field("adapter").select("remote_transcoder")
    provider_form.save

    expect(provider_form.field("name")).to have_errors("Required")
    expect(provider_form.field("config.worker_url")).to have_errors("Required")
    expect(provider_form.field("credentials.shared_secret")).to have_errors("Required")

    provider_form.field("name").fill_in("Homelab")
    provider_form.field("config.worker_url").fill_in("https://worker.example.com")
    provider_form.field("config.video_codecs").fill_in("h264, av1")
    provider_form.field("config.fallback_mp4_enabled").toggle
    provider_form.field("credentials.shared_secret").fill_in("top_secret_val")
    provider_form.save

    expect(toasts).to have_success(I18n.t("admin_js.admin.config.video.saved"))

    provider_form.visit_edit(VideoProvider.find_by(name: "Homelab"))

    expect(provider_form.field("config.worker_url")).to have_value("https://worker.example.com")
    expect(provider_form.field("config.video_codecs")).to have_value("h264, av1")
    expect(provider_form.field("config.max_height")).to have_value("1080")
    expect(provider_form.field("config.fallback_mp4_enabled")).to be_unchecked
    expect(provider_form.field("config.storyboard_enabled")).to be_checked
    expect(provider_form.field("credentials.shared_secret")).to have_value("")
  end

  it "shows an admin the settings of the service they pick" do
    provider_form.visit_new
    provider_form.field("adapter").select("remote_transcoder")

    expect(provider_form).to have_setting("config.worker_url")
    expect(provider_form).to have_no_setting("backup_to_store")

    provider_form.field("adapter").select("bunny_stream")

    expect(provider_form).to have_setting("config.library_id")
    expect(provider_form).to have_setting("credentials.api_key")
    expect(provider_form).to have_setting("backup_to_store")
    expect(provider_form).to have_no_setting("config.worker_url")
  end

  it "lets an admin lift a monthly encoding allowance" do
    provider =
      VideoProvider.create!(
        name: "Homelab",
        adapter: "remote_transcoder",
        config: {
          "worker_url" => "https://worker.example.com",
        },
        credentials: {
          "shared_secret" => "top_secret_val",
        },
      )
    provider.create_video_credit_allocation!(monthly_encoded_minutes: 500)

    provider_form.visit_edit(provider)
    expect(provider_form.field("monthly_encoded_minutes")).to have_value("500")

    provider_form.field("monthly_encoded_minutes").fill_in("0")
    provider_form.save
    expect(toasts).to have_success(I18n.t("admin_js.admin.config.video.saved"))

    provider_form.visit_edit(provider)
    expect(provider_form.field("monthly_encoded_minutes")).to have_value("0")
  end
end
