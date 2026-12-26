# frozen_string_literal: true

RSpec.describe "Creating posts with many chat transcripts", type: :request do
  fab!(:user) { Fabricate(:user, trust_level: TrustLevel[0]) }

  before do
    SiteSetting.chat_enabled = true
    # The largest value the setting allows, so the body can hold enough
    # placeholders to put the quadratic restore far past the cook budget.
    SiteSetting.max_post_length = 150_000
  end

  # Every transcript mints one hoisted placeholder, and restoring them used to
  # rescan the whole cooked document once per placeholder. 5,000 of them is
  # 134,999 bytes, inside max_post_length above.
  def attack_body
    Array.new(5_000) { "[chat quote=a;1;2]x[/chat]" }.join("\n")
  end

  it "creates the post within the cook budget" do
    raw = attack_body
    expect(raw.bytesize).to be < SiteSetting.max_post_length

    sign_in(user)

    post "/posts.json",
         params: {
           title: "A topic with many chat transcripts",
           raw: raw,
           typing_duration_msecs: 60_000,
           composer_open_duration_msecs: 60_000,
         }

    expect(response.status).to eq(200)
    expect(response.parsed_body).to have_key("id")
  end
end
