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

  def open_captions_menu
    find("button[data-identifier='live-captions-menu']").click
    expect(page).to have_css(".fk-d-menu[data-identifier='live-captions-menu']")
  end

  def model_menu
    PageObjects::Components::DMenu.new(".live-caption-settings__model-select", "live-stt-model")
  end

  it "hides the captions button when the site setting is off" do
    SiteSetting.live_subtitles_enabled = false
    stub_webgpu
    join_room

    expect(page).to have_no_css(".live-call-controls__captions-combo")

    open_voice_settings
    within(".live-voice-settings") do
      expect(page).to have_no_content(I18n.t("js.live.caption_settings.model"))
    end
  end

  it "toggles captions from the call bar, exposes transcript recording under captions, and saves the caption model in caption settings" do
    SiteSetting.live_subtitles_enabled = true
    stub_webgpu
    join_room

    expect(page).to have_css(".live-call-controls__captions-combo")
    captions_toggle = find(".live-call-controls__captions-combo .live-call-controls__combo-main")
    expect(captions_toggle).to have_css("svg.d-icon-far-closed-captioning")
    captions_toggle.click
    expect(page).to have_css(
      ".live-call-controls__captions-combo .live-call-controls__combo-main.--active svg.d-icon-closed-captioning",
    )
    expect(page).to have_css(".live-captions", visible: :all)

    captions_toggle.click
    expect(page).to have_no_css(
      ".live-call-controls__captions-combo .live-call-controls__combo-main.--active",
    )
    expect(captions_toggle).to have_css("svg.d-icon-far-closed-captioning")
    expect(page).to have_no_css(".live-captions", visible: :all)

    find("button[data-identifier='live-room-menu']").click
    within(".fk-d-menu[data-identifier='live-room-menu']") do
      expect(page).to have_no_content(I18n.t("js.live.transcript.start"))
    end
    find("button[data-identifier='live-room-menu']").click

    open_captions_menu
    within(".fk-d-menu[data-identifier='live-captions-menu']") do
      expect(page).to have_button(I18n.t("js.live.transcript.start"))
      click_button(I18n.t("js.live.caption_settings.title"))
    end
    expect(page).to have_css(".live-caption-settings-modal")

    within(".live-caption-settings-modal") do
      expect(page).to have_css(
        ".live-caption-settings__description",
        text: I18n.t("js.live.caption_settings.description"),
      )
      expect(page).to have_css(".live-caption-settings__languages")
      expect(find(".live-caption-settings__model-select")["aria-labelledby"]).to eq(
        "live-caption-settings-model-label",
      )
      expect(page).to have_no_css(".d-toggle-switch")
    end

    expect(model_menu).to have_value(I18n.t("js.live.caption_settings.models.cohere_2_nano"))
    expect(page.evaluate_script("localStorage.getItem('voice:stt-model') === null")).to eq(true)

    menu = model_menu
    menu.expand
    expect(page).to have_css(".live-stt-model-option__description", count: 4)
    expect(page).to have_css(".live-stt-model-option__languages", count: 4)
    expect(page).to have_css(
      ".live-stt-model-option[data-model='cohere_2_nano'] .live-stt-model-option__check",
    )
    menu.option(".live-stt-model-option[data-model='ultra']").click

    expect(model_menu).to have_value(I18n.t("js.live.caption_settings.models.ultra"))
    expect(page.evaluate_script("localStorage.getItem('voice:stt-model')")).to eq("ultra")
  end
end
