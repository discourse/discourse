# frozen_string_literal: true

require_relative "../support/live_fake_media"

describe "Live subtitles" do
  fab!(:user)
  fab!(:admin)
  fab!(:room) { Fabricate(:live_room, name: "Live Room", creator: admin, public: true) }

  before do
    user.activate
    SiteSetting.live_enabled = true
    SiteSetting.live_mesh_privacy_warning_enabled = false
    SiteSetting.live_allowed_groups =
      "#{Group::AUTO_GROUPS[:anonymous_users]}|#{Group::AUTO_GROUPS[:logged_in_users]}"
    sign_in(user)
    install_live_fake_media
  end

  def stub_webgpu
    page.driver.with_browser_page { |browser_page| browser_page.add_init_script(script: <<~JS) }
        if (!navigator.gpu) {
          Object.defineProperty(navigator, "gpu", { configurable: true, value: {} });
        }
      JS
  end

  def join_room
    visit("/live/r/#{room.slug}")
    click_button(I18n.t("js.live.room.join"))
    expect(page).to have_css(".live-room-page__leave")
  end

  def open_voice_settings
    find("button[data-identifier='live-audio-menu']").click
    within(".fk-d-menu[data-identifier='live-audio-menu']") do
      click_button(I18n.t("js.live.voice_settings.audio_settings"))
    end
    expect(page).to have_css(".live-voice-settings-modal")
  end

  def model_menu
    PageObjects::Components::DMenu.new(
      ".live-voice-settings__subtitles-model-select",
      "live-stt-model",
    )
  end

  it "hides the subtitles toggle when the site setting is off" do
    SiteSetting.live_subtitles_enabled = false
    stub_webgpu
    join_room
    open_voice_settings

    within(".live-voice-settings") do
      expect(page).to have_no_content(I18n.t("js.live.voice_settings.subtitles"))
    end
  end

  it "enables the caption overlay with the default model and then saves a different model" do
    SiteSetting.live_subtitles_enabled = true
    stub_webgpu
    join_room
    open_voice_settings

    within(".live-voice-settings") do
      expect(page).to have_content(I18n.t("js.live.voice_settings.subtitles"))
    end

    expect(model_menu).to have_value(
      I18n.t("js.live.voice_settings.subtitles_models.cohere_2_nano"),
    )
    expect(page.evaluate_script("localStorage.getItem('voice:stt-model') === null")).to eq(true)

    toggle = PageObjects::Components::DToggleSwitch.new(".live-voice-settings__subtitles-toggle")
    toggle.toggle
    expect(toggle.checked?).to eq(true)

    find(".modal-close").click
    expect(page).to have_css(".live-captions", visible: :all)

    open_voice_settings
    toggle.toggle
    expect(toggle.unchecked?).to eq(true)

    menu = model_menu
    menu.expand
    expect(page).to have_css(".live-stt-model-option__languages", count: 4)
    menu.option(".live-stt-model-option[data-model='ultra']").click

    expect(model_menu).to have_value(I18n.t("js.live.voice_settings.subtitles_models.ultra"))
    expect(page.evaluate_script("localStorage.getItem('voice:stt-model')")).to eq("ultra")
  end
end
