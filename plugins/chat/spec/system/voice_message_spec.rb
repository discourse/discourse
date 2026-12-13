# frozen_string_literal: true

RSpec.describe "Recording a chat voice message" do
  fab!(:current_user, :user)
  fab!(:channel, :chat_channel)

  let(:chat) { PageObjects::Pages::Chat.new }
  let(:channel_page) { PageObjects::Pages::ChatChannel.new }
  let(:cdp) { PageObjects::CDP.new }

  before do
    chat_system_bootstrap
    SiteSetting.chat_voice_recording_enabled = true
    SiteSetting.authorized_extensions += "|weba|m4a|ogg"
    channel.add(current_user)
    sign_in(current_user)
  end

  def start_recording(reply_to: nil)
    chat.visit_channel(channel)
    channel_page.reply_to(reply_to) if reply_to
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
    Fabricate(:chat_message, chat_channel: channel, user: current_user)
    start_recording
    pattern = %r{/uploads\.json(?:\?|$)}
    page.driver.with_browser_page do |browser_page|
      browser_page.route(
        pattern,
        ->(route, _request) do
          route.fulfill(
            status: 422,
            contentType: "application/json",
            body: { errors: ["Upload rejected"] }.to_json,
          )
        end,
      )
      find(".chat-voice-recorder__send").click
      expect(page).to have_css(".chat-composer-upload__retry")
      find(".dialog-footer .btn-primary").click
      find(".chat-composer__input").send_keys(:up)
      within(".chat-composer-upload") do
        find(".chat-audio-player__playback").click
        expect(page).to have_css(".d-icon-pause")
      end
    ensure
      browser_page.unroute(pattern)
    end

    original_url = page.evaluate_script("document.querySelector('.chat-composer-upload audio').src")
    page.execute_script(<<~JS)
      window.retriedAudio = document.querySelector('.chat-composer-upload audio');
    JS
    find(".chat-composer-upload__retry").click
    expect(page).to have_css(".chat-message .chat-audio-player")
    expect(page).to have_no_css(".chat-composer-upload")
    expect(page.evaluate_script("window.retriedAudio.src")).to eq(original_url)
  end

  it "plays the recorded audio while the upload is in progress" do
    start_recording
    cdp.with_paused_request(%r{/uploads\.json(?:\?|$)}) do
      find(".chat-voice-recorder__send").click
      within(".chat-composer-upload--in-progress") do
        find(".chat-audio-player__playback").click
        expect(page).to have_css(".chat-audio-player__playback .d-icon-pause")
        expect(page).to have_css("audio[src^='blob:']", visible: :all)
      end
    end

    expect(page).to have_css(".chat-message .chat-audio-player")
    expect(page).to have_no_css(".chat-composer-upload")
  end

  it "offers no second recording while the first one uploads" do
    start_recording
    cdp.with_paused_request(%r{/uploads\.json(?:\?|$)}) do
      find(".chat-voice-recorder__send").click
      expect(page).to have_css(".chat-composer-upload--in-progress")
      expect(page).to have_no_css(".chat-voice-recorder__start")
    end

    expect(page).to have_css(".chat-message .chat-audio-player")
  end

  it "keeps focus on the recorder controls" do
    start_recording
    expect(page).to have_css(".chat-voice-recorder__pause:focus")

    find(".chat-voice-recorder__cancel").click
    expect(page).to have_css(".chat-voice-recorder__start:focus")
  end

  it "lets the paused recording be played back before sending it" do
    start_recording
    find(".chat-voice-recorder__pause").click
    within(".chat-voice-recorder") do
      find(".chat-audio-player__playback").click
      expect(page).to have_css(".chat-audio-player__playback .d-icon-pause")
    end

    find(".chat-voice-recorder__send").click
    expect(page).to have_css(".chat-message .chat-audio-player")
  end

  it "keeps sending the recording when a second file exceeds the upload limit" do
    SiteSetting.simultaneous_uploads = 1
    start_recording
    cdp.with_paused_request(%r{/uploads\.json(?:\?|$)}) do |request|
      find(".chat-voice-recorder__send").click
      request.wait
      attach_file(
        "channel-file-uploader",
        file_from_fixtures("logo.png", "images").path,
        make_visible: true,
      )
      find(".dialog-footer .btn-primary").click
    end

    expect(page).to have_css(".chat-message .chat-audio-player")
    expect(page).to have_no_css(".chat-composer-upload")
  end

  it "keeps both attachments in the draft when another upload finishes before the recording" do
    start_recording
    cdp.with_paused_request(%r{/uploads\.json(?:\?|$)}) do |request|
      find(".chat-voice-recorder__send").click
      request.wait
      attach_file(
        "channel-file-uploader",
        file_from_fixtures("logo.png", "images").path,
        make_visible: true,
      )
      expect(page).to have_css(
        ".chat-composer-upload--image:not(.chat-composer-upload--in-progress)",
      )
    end

    expect(page).to have_css(
      ".chat-composer-upload:not(.chat-composer-upload--in-progress)",
      count: 2,
    )
    channel_page.click_send_message
    within(".chat-message") do
      expect(page).to have_css(".chat-audio-player")
      expect(page).to have_css(".chat-img-upload")
    end
  end

  it "sends a voice reply to the selected message when the target stays the same" do
    original = Fabricate(:chat_message, chat_channel: channel)
    start_recording(reply_to: original)
    find(".chat-voice-recorder__send").click

    expect(page).to have_css(".chat-message .chat-audio-player")
    try_until_success do
      expect(channel.chat_messages.where(user: current_user).pluck(:in_reply_to_id)).to eq(
        [original.id],
      )
    end
  end

  it "keeps the recording as a draft when the reply target changes during upload" do
    original = Fabricate(:chat_message, chat_channel: channel)
    replacement = Fabricate(:chat_message, chat_channel: channel)
    start_recording(reply_to: original)

    cdp.with_paused_request(%r{/uploads\.json(?:\?|$)}) do |request|
      find(".chat-voice-recorder__send").click
      request.wait
      channel_page.reply_to(replacement)
      expect(channel_page.composer.message_details).to be_replying_to(replacement)
    end

    expect(page).to have_css(".chat-composer-upload:not(.chat-composer-upload--in-progress)")
    expect(page).to have_no_css(".chat-message .chat-audio-player")
    channel_page.click_send_message
    expect(page).to have_css(".chat-message .chat-audio-player")
    try_until_success do
      expect(channel.chat_messages.where(user: current_user).pluck(:in_reply_to_id)).to eq(
        [replacement.id],
      )
    end
  end

  it "keeps the recording as a draft when text is typed before its upload finishes" do
    start_recording
    cdp.with_paused_request(%r{/uploads\.json(?:\?|$)}) do
      find(".chat-voice-recorder__send").click
      expect(page).to have_css(".chat-composer-upload--in-progress")
      channel_page.composer.fill_in(with: "about this")
    end

    expect(page).to have_no_css(".chat-composer-upload--in-progress")
    expect(page).to have_no_css(".chat-message .chat-audio-player")
    find(".chat-composer-button.-send").click
    expect(page).to have_css(".chat-message .chat-audio-player")
  end
end
