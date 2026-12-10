# frozen_string_literal: true

describe PostLocalizationCreator do
  fab!(:user)
  fab!(:post)
  fab!(:group)

  let(:locale) { "ja" }
  let(:raw) { "これは翻訳です。" }

  before do
    SiteSetting.content_localization_enabled = true
    SiteSetting.content_localization_supported_locales = "ja"
    SiteSetting.content_localization_allowed_groups = group.id.to_s
    group.add(user)
  end

  it "creates a post localization record" do
    localization = described_class.create(post:, locale:, raw:, user:)

    expect(PostLocalization.find(localization.id)).to have_attributes(
      post_id: post.id,
      locale:,
      raw:,
      localizer_user_id: user.id,
      cooked: PrettyText.cook(raw),
    )
  end

  it "enqueues ProcessLocalizedCook job" do
    loc = described_class.create(post:, locale:, raw:, user:)

    expect_job_enqueued(job: :process_localized_cooked, args: { post_localization_id: loc.id })
  end

  it "keeps a cached onebox resolving to media as a link when the localizer can't embed media" do
    url = "https://image.com/picture"
    Oneboxer.stubs(:cached_onebox).with(url).returns(Onebox::Engine::ImageOnebox.new(url).to_html)
    SiteSetting.embedded_media_post_allowed_groups = Fabricate(:group, users: [post.user]).id.to_s

    localization = described_class.create(post:, locale:, raw: url, user:)

    expect(Nokogiri::HTML5.fragment(localization.cooked).css("img")).to be_empty
  end

  it "rejects a locale in the post's own language" do
    post.update!(locale: "ja_JP")

    expect { described_class.create(post:, locale:, raw:, user:) }.to raise_error(
      Discourse::InvalidParameters,
    )
    expect(PostLocalization.where(post:)).to be_empty
  end

  it "rejects raw longer than max_post_length before cooking it" do
    allow(PrettyText).to receive(:cook).and_call_original

    expect {
      described_class.create(post:, locale:, raw: "a" * (SiteSetting.max_post_length + 1), user:)
    }.to raise_error(Discourse::InvalidParameters)

    expect(PrettyText).not_to have_received(:cook)
    expect(PostLocalization.where(post:).count).to eq(0)
  end

  it "accepts raw of exactly max_post_length" do
    expect {
      described_class.create(post:, locale:, raw: "a" * SiteSetting.max_post_length, user:)
    }.to change { PostLocalization.where(post:).count }.by(1)
  end

  context "with author localization" do
    fab!(:author) { Fabricate(:user, refresh_auto_groups: true) }
    fab!(:author_post) { Fabricate(:post, user: author) }
    fab!(:other_post, :post)

    before { SiteSetting.content_localization_allow_author_localization = true }

    it "allows post author to create localization for their own post" do
      localization = described_class.create(post: author_post, locale:, raw:, user: author)

      expect(localization).to have_attributes(
        post_id: author_post.id,
        locale:,
        raw:,
        localizer_user_id: author.id,
      )
    end

    it "raises permission error if user is not the post author" do
      expect {
        described_class.create(post: other_post, locale:, raw:, user: author)
      }.to raise_error(Discourse::InvalidAccess)
    end
  end
end
