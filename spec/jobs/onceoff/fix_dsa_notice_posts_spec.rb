# frozen_string_literal: true

RSpec.describe Jobs::FixDsaNoticePosts do
  fab!(:group)
  fab!(:admin)

  fab!(:restricted_category) do
    Fabricate(
      :private_category,
      name: "Layoff planning",
      slug: "redundancies",
      group: Group[:staff],
    )
  end

  let(:attributes) do
    {
      content_url: "https://example.com/listing/123?a=1&b=2",
      explanation: "This listing advertises counterfeit goods, see #redundancies for details.",
      name: "Pat O'Brien #redundancies",
      email: "pat@example.com",
    }
  end

  def legacy_render(notice)
    escape =
      lambda do |value|
        ERB::Util.html_escape(
          value.gsub(/[\\`*_{}\[\]()#+.!|~=:\/-]/) { |character| "\\#{character}" },
        ).gsub("@", "&#64;")
      end

    I18n.t(
      "dsa_notice.summary",
      reference: notice.reference,
      content_url: "<#{notice.content_url}>",
      explanation: escape.call(notice.explanation),
      reporter_email:
        "[#{escape.call(notice.email)}](mailto:#{ERB::Util.url_encode(notice.email)})",
      reporter_name: escape.call(notice.name),
    )
  end

  def create_legacy_notice
    notice = Dsa::Notice.create_with_post!(attributes:, group:)
    raw = legacy_render(notice)
    notice.post.update_columns(raw:, cooked: notice.post.cook(raw))
    notice.post.sync_first_post_caches
    notice
  end

  it "rewrites notice posts that were stored before reporter text was rendered literally" do
    notice = create_legacy_notice
    legacy_fragment = Nokogiri::HTML5.fragment(notice.post.reload.cooked)

    expect(legacy_fragment.css("a.hashtag-cooked").map(&:text)).to include(restricted_category.name)
    expect(notice.post.topic.reload.excerpt).to include(restricted_category.name)

    described_class.new.execute_onceoff(nil)

    post = notice.post.reload
    fragment = Nokogiri::HTML5.fragment(post.cooked)

    expect(post.raw).to eq(notice.summary)
    expect(fragment.css("a.hashtag-cooked")).to be_empty
    expect(fragment.text).not_to include(restricted_category.name)
    expect(post.topic.reload.excerpt).not_to include(restricted_category.name)
    expect(fragment.text).to include(attributes[:name], attributes[:explanation])
    expect(fragment.css("a").map { |link| link["href"] }).to include(attributes[:content_url])
    expect(Nokogiri::HTML5.fragment(post.cook(post.raw)).css("a.hashtag-cooked")).to be_empty
  end

  it "keeps posts that staff edited" do
    notice = create_legacy_notice
    notice.post.revise(admin, { raw: "Staff reviewed this report." }, force_new_version: true)

    described_class.new.execute_onceoff(nil)

    expect(notice.post.reload.raw).to eq("Staff reviewed this report.")
  end

  it "keeps posts that staff edited without creating a revision" do
    notice = create_legacy_notice
    notice.post.revise(admin, { raw: "Staff reviewed this report." }, skip_revision: true)

    described_class.new.execute_onceoff(nil)

    post = notice.post.reload
    expect(post.version).to eq(1)
    expect(post.last_editor_id).to eq(admin.id)
    expect(post.raw).to eq("Staff reviewed this report.")
  end

  it "rewrites posts that are currently deleted" do
    notice = create_legacy_notice
    notice.post.trash!

    described_class.new.execute_onceoff(nil)

    expect(notice.post.reload.raw).to eq(notice.summary)
  end

  it "is idempotent" do
    notice = create_legacy_notice

    described_class.new.execute_onceoff(nil)
    expect { described_class.new.execute_onceoff(nil) }.not_to change {
      notice.post.reload.attributes
    }
  end

  it "ignores notices without a post" do
    Dsa::Notice.create!(attributes)

    expect { described_class.new.execute_onceoff(nil) }.not_to raise_error
  end
end
