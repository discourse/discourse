# frozen_string_literal: true

require Rails.root.join("db/post_migrate/20261203073329_sanitize_topic_localization_excerpts.rb")

describe SanitizeTopicLocalizationExcerpts do
  it "escapes legacy markup without changing cooked hashtag excerpts" do
    topic = Fabricate(:topic)
    raw_excerpt =
      "猫 <form action='https://example.com'>Log in</form> <table>Info</table> &amp; friends"
    cooked_excerpt =
      Post.excerpt(
        '<p>See <a class="hashtag-cooked" href="/c/general"><span class="hashtag-icon-placeholder"></span><span>general</span></a> please</p>',
        SiteSetting.topic_excerpt_maxlength,
        strip_links: true,
        strip_images: true,
      )
    cooked = Fabricate(:topic_localization, topic:, locale: "fr", excerpt: cooked_excerpt)
    extra =
      Fabricate(
        :topic_localization,
        topic:,
        locale: "es",
        excerpt: '<span class="hashtag-icon-placeholder"></span>General</span></span>',
      )
    raw = Fabricate(:topic_localization, topic:, locale: "ja", excerpt: raw_excerpt)

    stub_const(described_class, :BATCH_SIZE, 1) { 2.times { described_class.new.up } }

    expect(raw.reload.excerpt).to eq(
      "猫 &lt;form action='https://example.com'&gt;Log in&lt;/form&gt; " \
        "&lt;table&gt;Info&lt;/table&gt; &amp; friends",
    )
    expect(cooked_excerpt).to include('<span class="hashtag-icon-placeholder">')
    expect(cooked.reload.excerpt).to eq(cooked_excerpt)
    expect(extra.reload.excerpt).to eq(
      '&lt;span class="hashtag-icon-placeholder"&gt;&lt;/span&gt;General&lt;/span&gt;&lt;/span&gt;',
    )
  end
end
