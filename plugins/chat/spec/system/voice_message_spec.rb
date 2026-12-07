# frozen_string_literal: true

RSpec.describe "Recording a chat voice message" do
  fab!(:current_user, :user)
  fab!(:channel, :chat_channel)

  let(:chat) { PageObjects::Pages::Chat.new }
  let(:cdp) { PageObjects::CDP.new }

  before do
    chat_system_bootstrap
    SiteSetting.chat_voice_recording_enabled = true
    SiteSetting.authorized_extensions += "|weba|m4a|ogg"
    channel.add(current_user)
    sign_in(current_user)
  end

  def start_recording
    chat.visit_channel(channel)
    expect(page).to have_css(".chat-voice-recorder__start")
    page.execute_script(<<~JS)
      navigator.mediaDevices.getUserMedia = async () => {
        const context = new AudioContext();
        const output = context.createMediaStreamDestination();
        const tone = context.createOscillator();
        tone.connect(output);
        tone.start();
        await context.resume();
        return output.stream;
      };
    JS
    find(".chat-voice-recorder__start").click
    expect(page).to have_css(".chat-voice-recorder__waveform path[d]")
    expect(page).to have_css(".chat-voice-recorder__duration", text: "0:02")
  end

  it "keeps a failed voice recording playable and retries the original file" do
    start_recording
    pattern = %r{/uploads\.json(?:\?|$)}
    page.driver.with_playwright_page do |browser|
      browser.route(
        pattern,
        ->(route, _request) do
          route.fulfill(
            status: 422,
            contentType: "application/json",
            body: { errors: ["Upload rejected"] }.to_json,
          )
        end,
      )
      find(".chat-voice-recorder__finish").click
      expect(page).to have_css(".chat-composer-upload__retry")
      find(".dialog-footer .btn-primary").click
      within(".chat-composer-upload") do
        find(".chat-audio-player__playback").click
        expect(page).to have_css(".d-icon-pause")
      end
    ensure
      browser.unroute(pattern)
    end

    original_url = page.evaluate_script("document.querySelector('.chat-composer-upload audio').src")
    find(".chat-composer-upload__retry").click
    expect(page).to have_no_css(".chat-composer-upload--in-progress")
    expect(page).to have_css(".chat-composer-upload audio[src='#{original_url}']", visible: :all)
    find(".chat-composer-button.-send").click
    expect(page).to have_css(".chat-message .chat-audio-player")
  end

  it "plays the recorded audio while the upload is in progress" do
    start_recording
    cdp.with_slow_upload do
      find(".chat-voice-recorder__finish").click
      within(".chat-composer-upload--in-progress") do
        find(".chat-audio-player__playback").click
        expect(page).to have_css(".chat-audio-player__playback .d-icon-pause")
        expect(page).to have_css("audio[src^='blob:']", visible: :all)
      end
    end

    expect(page).to have_no_css(".chat-composer-upload--in-progress")
    expect(page).to have_css(".chat-audio-player__playback")
  end
end
