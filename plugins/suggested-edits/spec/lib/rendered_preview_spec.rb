# frozen_string_literal: true

RSpec.describe DiscourseSuggestedEdits::RenderedPreview do
  fab!(:suggester, :user)
  fab!(:post) do
    Fabricate(:post, raw: "Intro paragraph.\n\nOriginal sentence here.\n\nOutro paragraph.")
  end

  let(:suggested_raw) { "Intro paragraph.\n\nUpdated sentence here.\n\nOutro paragraph." }

  def create_suggestion(raw: suggested_raw)
    suggestion =
      Fabricate(
        :suggested_edit,
        post: post,
        user: suggester,
        raw_suggestion: raw,
        base_post_version: post.version,
      )

    DiscourseSuggestedEdits::ChangeExtractor
      .call(original_raw: post.raw, new_raw: raw)
      .each { |change| suggestion.edit_changes.create!(change) }

    suggestion.reload
  end

  def diff_limit_exceeded
    ONPDiff::DiffLimitExceeded.new(
      comparisons_used: 1,
      comparison_budget: 1,
      left_size: 1,
      right_size: 1,
    )
  end

  it "returns focused rendered changes keyed by raw hunk id without a full source preview" do
    suggestion = create_suggestion

    preview = described_class.call(suggestion)

    expect(preview.keys).to contain_exactly(:available, :changes, :gaps, :full_post)
    expect(preview[:available]).to eq(true)
    expect(preview[:changes].map { |change| change[:id] }).to eq(suggestion.edit_changes.pluck(:id))
    change = preview[:changes].sole
    expect(change.keys).to contain_exactly(:id, :available, :inline, :side_by_side)
    expect(change[:available]).to eq(true)
    expect(change[:inline]).to start_with('<div class="inline-diff">')
    expect(change[:inline]).to match(%r{<del>Original\s*</del>})
    expect(change[:inline]).to match(%r{<ins>Updated\s*</ins>})
    expect(Nokogiri::HTML5.fragment(change[:inline]).css("p").size).to eq(1)
    expect(
      Nokogiri::HTML5.fragment(change[:inline]).css(".suggested-edit-preview__gap"),
    ).to be_empty
    expect(change[:side_by_side]).to include(
      'class="revision-content --previous"',
      'class="revision-content --current"',
    )
  end

  it "resolves upload short urls and marks replaced images" do
    old_upload = Fabricate(:upload)
    new_upload = Fabricate(:upload)
    post.update_columns(raw: "Our lake:\n\n![lake|690x388](#{old_upload.short_url})\n\nThoughts?")
    raw = "Our lake:\n\n![lake|690x388](#{new_upload.short_url})\n\nThoughts?"

    preview = described_class.call(create_suggestion(raw: raw))[:changes].sole

    expect(preview[:side_by_side]).to include(old_upload.url, new_upload.url)
    expect(preview[:side_by_side]).not_to include("upload://")
    expect(preview[:inline]).to match(/<img[^>]*class="diff-del"[^>]*>/)
    expect(preview[:inline]).to match(/<img[^>]*class="diff-ins"[^>]*>/)
  end

  it "keeps a bare caption's inline markup and full sentence when only its tail changes" do
    post.update_columns(
      raw:
        "<p>Unchanged introduction.</p>\n" + '<img src="https://example.com/photo.png">' +
          "\nCaption <strong>bold</strong> original tail &lt;safe&gt; &amp; sound.",
    )
    cooked = Nokogiri::HTML5.fragment(post.cook(post.raw))
    expect(cooked.children.select(&:text?).map(&:text).join).to include(
      "original tail <safe> & sound.",
    )
    expect(cooked.search("./strong").text).to eq("bold")
    suggestion = create_suggestion(raw: post.raw.sub("original tail", "updated tail"))

    preview = described_class.call(suggestion)[:changes].sole

    expect(preview[:available]).to eq(true)
    sides = Nokogiri::HTML5.fragment(preview[:side_by_side])
    previous = sides.at_css("[class~='--previous']")
    current = sides.at_css("[class~='--current']")
    expect(previous.css("p").map { |paragraph| paragraph.text.strip }).to eq(
      ["Caption bold original tail <safe> & sound."],
    )
    expect(current.css("p").map { |paragraph| paragraph.text.strip }).to eq(
      ["Caption bold updated tail <safe> & sound."],
    )
    expect(sides.css("p > strong").map(&:text)).to eq(%w[bold bold])
    expect(sides.css("img, safe")).to be_empty
    inline = Nokogiri::HTML5.fragment(preview[:inline])
    expect(inline.css("p").size).to eq(1)
    expect(inline.css("p > strong").text).to eq("bold")
    expect(inline.css("del").text).to include("original")
    expect(inline.css("ins").text).to include("updated")
  end

  it "keeps both image replacements and bare caption edits in a single rendered hunk" do
    old_url = "https://example.com/old.png"
    new_url = "https://example.com/new.png"
    post.update_columns(
      raw: "<p>Unchanged paragraph.</p>\n<img src=\"#{old_url}\">\nOriginal caption.",
    )
    cooked = Nokogiri::HTML5.fragment(post.cook(post.raw))
    expect(cooked.children.select(&:text?).map(&:text).join).to include("Original caption.")
    suggestion =
      create_suggestion(raw: post.raw.sub(old_url) { new_url }.sub("Original", "Updated"))

    preview = described_class.call(suggestion)[:changes].sole

    expect(preview[:available]).to eq(true)
    inline = Nokogiri::HTML5.fragment(preview[:inline])
    expect(inline.css("img").map { |image| image["src"] }).to contain_exactly(old_url, new_url)
    expect(inline.css("del").text).to include("Original")
    expect(inline.css("ins").text).to include("Updated")
    sides = Nokogiri::HTML5.fragment(preview[:side_by_side])
    expect(
      sides.at_css("[class~='--previous']").css("p").map { |paragraph| paragraph.text.strip },
    ).to eq(["Original caption."])
    expect(
      sides.at_css("[class~='--current']").css("p").map { |paragraph| paragraph.text.strip },
    ).to eq(["Updated caption."])
  end

  it "replaces embeds with links without nesting paragraphs" do
    SiteSetting.allowed_iframes = "https://example.com/embed/"
    standalone = "<iframe src=\"https://example.com/embed/1\"></iframe>"
    inline = "Before <iframe src=\"https://example.com/embed/2\"></iframe> after"
    post.update_columns(raw: "#{standalone}\n\n#{post.raw}")

    result =
      described_class.call(create_suggestion(raw: "#{post.raw}\n\n#{standalone}\n\n#{inline}"))
    preview = result[:changes].sole
    current = Nokogiri::HTML5.fragment(preview[:side_by_side]).at_css("[class~='--current']")

    expect(current.css("iframe, p p")).to be_empty
    expect(current.css("p > ins > a, p > a").map { |link| link["href"] }).to eq(
      %w[https://example.com/embed/1 https://example.com/embed/2],
    )

    leading = Nokogiri::HTML5.fragment(result[:gaps].first[:html])
    expect(leading.css("iframe")).to be_empty
    expect(leading.css("a").map { |link| link["href"] }).to eq(%w[https://example.com/embed/1])
  end

  describe "hashtag permissions" do
    fab!(:readers, :group)
    fab!(:secret_category) { Fabricate(:private_category, group: readers, slug: "secret-plans") }

    before do
      readers.add(post.user)
      post.topic.update!(category: secret_category)
      post.update_columns(last_editor_id: Fabricate(:admin).id)
    end

    def hashtag_slugs(preview, side)
      Nokogiri::HTML5
        .fragment(preview[:side_by_side])
        .css(".revision-content[class~='#{side}'] a.hashtag-cooked")
        .map { |link| link["data-slug"] }
    end

    it "does not resolve hashtags the suggester adds but cannot see" do
      Fabricate(:category, slug: "public-plans")
      raw = "#{post.raw}\n\n#secret-plans #public-plans"

      preview = described_class.call(create_suggestion(raw: raw))[:changes].sole

      expect(hashtag_slugs(preview, "--current")).to eq(["public-plans"])
    end

    it "renders the current post as published while the suggestion loses hidden hashtags" do
      post.update_columns(raw: "#{post.raw}\n\n#secret-plans")
      raw = post.raw.sub("Original", "Updated")

      preview = described_class.call(create_suggestion(raw: raw))[:changes].sole

      expect(hashtag_slugs(preview, "--previous")).to eq(["secret-plans"])
      expect(hashtag_slugs(preview, "--current")).to be_empty
    end
  end

  it "does not change the post" do
    suggestion = create_suggestion

    original_post = post.attributes
    original_suggestion = suggestion.attributes
    original_changes = suggestion.edit_changes.map(&:attributes)

    described_class.call(suggestion)

    expect(post.attributes).to eq(original_post)
    expect(post.reload.attributes).to eq(original_post)
    expect(suggestion.reload.attributes).to eq(original_suggestion)
    expect(suggestion.edit_changes.map(&:attributes)).to eq(original_changes)
    expect(PostRevision.where(post_id: post.id)).not_to exist
  end

  it "is unavailable when the post changed without a new version" do
    suggestion = create_suggestion
    post.update_columns(raw: post.raw.sub("Outro", "Closing"))

    expect(described_class.call(suggestion.reload)).to eq(
      available: false,
      unavailable_reason: "post_changed",
    )
  end

  it "is unavailable when the post has a newer version" do
    suggestion = create_suggestion
    post.update_columns(version: post.version + 1)

    expect(described_class.call(suggestion.reload)).to include(
      available: false,
      unavailable_reason: "post_changed",
    )
  end

  it "is unavailable when the suggestion is stale" do
    suggestion = create_suggestion
    suggestion.update!(status: :stale)

    expect(described_class.call(suggestion)).to include(
      available: false,
      unavailable_reason: "post_changed",
    )
  end

  it "reports not_pending for resolved suggestions" do
    suggestion = create_suggestion

    %i[applied dismissed withdrawn].each do |status|
      suggestion.update!(status: status)

      expect(described_class.call(suggestion)).to include(
        available: false,
        unavailable_reason: "not_pending",
      )
    end
  end

  it "falls back to the source diff when secure upload rewriting hits a malformed upload URI" do
    enable_secure_uploads
    SiteSetting.login_required = true
    post.update_columns(
      raw: "Original sentence here.",
      cooked: '<p><a href="upload://foo%">broken</a></p>',
    )
    allow(Discourse).to receive(:warn_exception)

    suggestion = create_suggestion(raw: "Updated sentence here.")
    preview = described_class.call(suggestion)

    expect(preview[:available]).to eq(true)
    expect(preview[:changes]).to eq(
      [
        {
          id: suggestion.edit_changes.sole.id,
          available: false,
          unavailable_reason: "too_complex",
        },
      ],
    )
    expect(Discourse).to have_received(:warn_exception).at_least(:once)
  end

  it "falls back per change when a rendered diff exceeds its comparison budget" do
    suggestion = create_suggestion
    allow_any_instance_of(DiscourseDiff).to receive(:inline_html).and_raise(diff_limit_exceeded)

    preview = described_class.call(suggestion)

    expect(preview).to include(
      available: true,
      changes: [
        {
          id: suggestion.edit_changes.sole.id,
          available: false,
          unavailable_reason: "too_complex",
        },
      ],
    )
  end

  it "keeps other hunk previews when one candidate fails to cook" do
    suggestion = create_suggestion(raw: suggested_raw.sub("Outro", "Closing"))
    allow(Discourse).to receive(:warn_exception)
    allow_any_instance_of(Post).to receive(:cook).and_wrap_original do |method, raw, options|
      raise URI::InvalidURIError if raw.include?("Updated")
      method.call(raw, options)
    end

    preview = described_class.call(suggestion)

    expect(preview[:changes].map { |change| change[:available] }).to eq([false, true])
    expect(preview[:changes].first[:unavailable_reason]).to eq("too_complex")
    expect(preview[:changes].last[:inline]).to include("Closing")
  end

  it "falls back per change when the top-level block diff exceeds its comparison budget" do
    suggestion = create_suggestion
    allow_any_instance_of(ONPDiff).to receive(:paragraph_diff).and_raise(diff_limit_exceeded)

    preview = described_class.call(suggestion)

    expect(preview[:changes].sole).to eq(
      id: suggestion.edit_changes.sole.id,
      available: false,
      unavailable_reason: "too_complex",
    )
  end

  it "is unavailable for raw HTML posts" do
    suggestion = create_suggestion
    post.update_columns(cook_method: Post.cook_methods[:raw_html])

    expect(described_class.call(suggestion.reload)).to eq(
      available: false,
      unavailable_reason: "unsupported_post",
    )
  end

  it "cooks incomplete raw hunks within a list independently and keeps the enclosing block" do
    post.update_columns(
      raw: "Intro paragraph.\n\n- First item\n- Middle item\n- Last item\n\nOutro paragraph.",
    )
    suggestion =
      create_suggestion(
        raw: post.raw.sub("First item", "Updated first item").sub("Last item", "Updated last item"),
      )
    first, last = suggestion.edit_changes.to_a

    preview = described_class.call(suggestion)

    expect(preview[:gaps].map { |gap| gap.slice(:raw, :html, :covered) }).to eq(
      [
        { raw: post.raw[0...first.start_offset], html: "<p>Intro paragraph.</p>" },
        { raw: "- Middle item\n", covered: true },
        { raw: post.raw[last.end_offset..], html: "<p>Outro paragraph.</p>" },
      ],
    )
    [
      ["Updated first item", "Middle item", "Last item"],
      ["First item", "Middle item", "Updated last item"],
    ].each_with_index do |items, index|
      change = preview[:changes][index]
      current = Nokogiri::HTML5.fragment(change[:side_by_side]).at_css("[class~='--current']")
      expect(current.children.map(&:name)).to eq(["ul"])
      expect(current.css("li").map { |item| item.text.strip }).to eq(items)
      expect(Nokogiri::HTML5.fragment(change[:inline]).css("ul").size).to eq(1)
    end
  end

  it "keeps multiple separated rendered runs caused by one raw hunk" do
    old_url = "https://example.com/before"
    new_url = "https://example.com/after"
    post.update_columns(
      raw:
        "[First link][target]\n\nStable paragraph.\n\n[Last link][target]\n\n[target]: #{old_url}",
    )
    suggestion = create_suggestion(raw: post.raw.sub(old_url) { new_url })

    preview = described_class.call(suggestion)[:changes].sole

    expect(preview[:available]).to eq(true)
    current =
      Nokogiri::HTML5.fragment(preview[:side_by_side]).at_css(
        ".revision-content[class~='--current']",
      )
    expect(current.css("a").map { |link| link["href"] }).to eq([new_url, new_url])
    expect(current.css("p").map(&:text)).to eq(["First link", "Last link"])
    expect(Nokogiri::HTML5.fragment(preview[:inline]).css(".inline-diff").size).to eq(1)
    sides = Nokogiri::HTML5.fragment(preview[:side_by_side]).css(".revision-content")
    expect(sides.size).to eq(2)
    expect(sides.map { |side| side.css("p").map(&:text) }).to eq([["First link", "Last link"]] * 2)
    expect(sides.map { |side| side.children.map(&:name) }).to eq([%w[p div p]] * 2)
    expect(sides.map { |side| side.css(".suggested-edit-preview__gap").map(&:text) }).to eq(
      [["…"], ["…"]],
    )
    inline = Nokogiri::HTML5.fragment(preview[:inline])
    expect(inline.css(".suggested-edit-preview__gap").map(&:text)).to eq(["…"])
    expect(inline.css("p").map(&:text)).to eq(["First link", "Last link"])
  end

  it "keeps visible-equivalent raw edits available for source review" do
    post.update_columns(raw: "A paragraph.\n\nAnother paragraph.")
    suggestion = create_suggestion(raw: post.raw.sub("\n\n", "\n\n\n"))

    preview = described_class.call(suggestion)

    expect(preview).to include(
      available: true,
      changes: [
        {
          id: suggestion.edit_changes.sole.id,
          available: false,
          unavailable_reason: "no_visible_change",
        },
      ],
    )
    expect(preview[:gaps].map { |gap| gap[:raw] }).to eq(["A paragraph.\n\n", "Another paragraph."])
    expect(preview[:gaps].map { |gap| gap.key?(:html) }).to eq([false, false])
  end

  it "renders complete added and deleted blocks with an empty opposite side" do
    post.update_columns(raw: "Delete this paragraph.\n\nKeep this paragraph.\n\nFinal paragraph.")
    suggestion =
      create_suggestion(raw: "Keep this paragraph.\n\nFinal paragraph.\n\nAdded paragraph.")

    preview = described_class.call(suggestion)

    expect(preview[:changes].map { |change| change[:available] }).to eq([true, true])
    deletion, addition =
      preview[:changes].map { |change| Nokogiri::HTML5.fragment(change[:side_by_side]) }
    expect(deletion.at_css("[class~='--previous']").text).to eq("Delete this paragraph.")
    expect(deletion.at_css("[class~='--current']").text).to be_empty
    expect(addition.at_css("[class~='--previous']").text).to be_empty
    expect(addition.at_css("[class~='--current']").text).to eq("Added paragraph.")
  end

  it "falls back for all remaining changes after the maximum number of candidate cooks" do
    post.update_columns(raw: (1..4).map { |index| "Original paragraph #{index}." }.join("\n\n"))
    suggestion = create_suggestion(raw: post.raw.gsub("Original", "Updated"))
    cooked_inputs = []
    allow_any_instance_of(Post).to receive(:cook).and_wrap_original do |method, raw, options|
      cooked_inputs << raw
      method.call(raw, options)
    end

    stub_const(described_class, :MAX_CANDIDATE_COOKS, 2) do
      preview = described_class.call(suggestion)

      expect(preview[:changes].map { |change| change[:unavailable_reason] }).to eq(
        [nil, nil, "too_complex", "too_complex"],
      )
    end
    expect(cooked_inputs.size).to eq(3)
  end

  it "counts UTF-8 bytes including the base and stops at the cumulative raw budget" do
    post.update_columns(raw: "Original café.\n\nOriginal résumé.\n\nOriginal naïve.")
    suggestion = create_suggestion(raw: post.raw.gsub("Original", "Updated!"))
    cooked_inputs = []
    allow_any_instance_of(Post).to receive(:cook).and_wrap_original do |method, raw, options|
      cooked_inputs << raw
      method.call(raw, options)
    end

    stub_const(described_class, :MAX_RAW_BYTES, post.raw.bytesize * 3) do
      preview = described_class.call(suggestion)

      expect(preview[:changes].map { |change| change[:available] }).to eq([true, true, false])
      expect(preview[:changes].last[:unavailable_reason]).to eq("too_complex")
      expect(cooked_inputs.sum(&:bytesize)).to eq(described_class::MAX_RAW_BYTES)
    end
  end

  it "rejects a suggestion whose hunks do not exactly reconstruct its stored raw" do
    suggestion = create_suggestion
    suggestion.update!(raw_suggestion: "Unrelated proposed content.")

    expect(described_class.call(suggestion)).to eq(
      available: false,
      unavailable_reason: "post_changed",
    )
  end

  it "rejects hunks that no longer match the base" do
    suggestion = create_suggestion
    suggestion.edit_changes.sole.update!(before_text: "Mismatched original text.")

    expect(described_class.call(suggestion.reload)).to eq(
      available: false,
      unavailable_reason: "post_changed",
    )
  end

  describe "context gaps" do
    it "returns exact leading, two between and trailing gaps using stable raw change ids" do
      image_url = "https://example.com/unchanged.png"
      post.update_columns(
        raw:
          "Leading café.\n\nFirst original.\n\nBetween first and second.\n\nSecond original.\n\n![unchanged](#{image_url})\n\nThird original.\n\nTrailing résumé.",
      )
      suggestion = create_suggestion(raw: post.raw.gsub("original", "updated"))
      first, second, third = suggestion.edit_changes.to_a
      cooked_inputs = []
      allow_any_instance_of(Post).to receive(:cook).and_wrap_original do |method, raw, options|
        cooked_inputs << raw
        method.call(raw, options)
      end

      preview = described_class.call(suggestion)

      expect(preview[:changes].map { |change| change[:available] }).to eq([true, true, true])
      gaps = preview[:gaps]
      expect(gaps.map { |gap| gap.except(:html) }).to eq(
        [
          {
            id: "start-#{first.id}",
            before_change_id: first.id,
            after_change_id: nil,
            raw: "Leading café.\n\n",
          },
          {
            id: "#{first.id}-#{second.id}",
            before_change_id: second.id,
            after_change_id: first.id,
            raw: "\nBetween first and second.\n\n",
          },
          {
            id: "#{second.id}-#{third.id}",
            before_change_id: third.id,
            after_change_id: second.id,
            raw: "\n![unchanged](#{image_url})\n\n",
          },
          {
            id: "#{third.id}-end",
            before_change_id: nil,
            after_change_id: third.id,
            raw: "\nTrailing résumé.",
          },
        ],
      )
      expect(gaps.map { |gap| gap.key?(:html) }).to eq([true] * 4)
      expect(gaps.values_at(0, 1, 3).map { |gap| Nokogiri::HTML5.fragment(gap[:html]).text }).to eq(
        ["Leading café.", "Between first and second.", "Trailing résumé."],
      )
      expect(
        Nokogiri::HTML5.fragment(gaps[2][:html]).css("img").map { |image| image["src"] },
      ).to eq([image_url])
      expect(
        [
          gaps[0][:raw],
          first.before_text,
          gaps[1][:raw],
          second.before_text,
          gaps[2][:raw],
          third.before_text,
          gaps[3][:raw],
        ].join,
      ).to eq(post.raw)
      expect(cooked_inputs.size).to eq(4)
      expect(cooked_inputs.first).to eq(post.raw)
      expect(
        gaps.map do |gap|
          Nokogiri::HTML5.fragment(gap[:html]).css("ins, del, .diff-ins, .diff-del").size
        end,
      ).to eq([0] * 4)
    end

    it "omits whitespace-only leading and trailing gaps" do
      post.update_columns(raw: "\n\nFirst original.\n\nBetween paragraphs.\n\nSecond original.\n\n")
      suggestion = create_suggestion(raw: post.raw.gsub("original", "updated"))
      first, second = suggestion.edit_changes.to_a

      preview = described_class.call(suggestion)

      expect(preview[:gaps]).to eq(
        [
          {
            id: "#{first.id}-#{second.id}",
            before_change_id: second.id,
            after_change_id: first.id,
            raw: "\nBetween paragraphs.\n\n",
            html: "<p>Between paragraphs.</p>",
          },
        ],
      )
    end

    it "uses consumed base positions and insertion anchors around deletions and additions" do
      post.update_columns(raw: "Leading.\n\nRemove paragraph.\n\nBetween.\n\nTrailing.")
      suggestion = create_suggestion(raw: "Leading.\n\nBetween.\n\nNew paragraph.\n\nTrailing.")
      deletion, insertion = suggestion.edit_changes.to_a
      expect(deletion.after_text).to be_empty
      expect(insertion.before_text).to be_empty

      preview = described_class.call(suggestion)

      expect(preview[:changes].map { |change| change[:available] }).to eq([true, true])
      expect(preview[:gaps].map { |gap| Nokogiri::HTML5.fragment(gap[:html]).text }).to eq(
        %w[Leading. Between. Trailing.],
      )
      gaps = preview[:gaps]
      expect(
        [
          gaps[0][:raw],
          deletion.before_text,
          gaps[1][:raw],
          insertion.before_text,
          gaps[2][:raw],
        ].join,
      ).to eq(post.raw)
      expect(gaps.map { |gap| gap.values_at(:after_change_id, :before_change_id) }).to eq(
        [[nil, deletion.id], [deletion.id, insertion.id], [insertion.id, nil]],
      )
    end

    it "keeps the complete base interval between pure insertions at both document edges" do
      post.update_columns(raw: "Middle content.\n\nLast content.\n")
      suggestion = create_suggestion(raw: "New opening.\n\n#{post.raw}\n\nNew ending.")
      first, last = suggestion.edit_changes.to_a
      expect([first.before_text, last.before_text]).to eq(["", ""])

      preview = described_class.call(suggestion)

      expect(preview[:gaps]).to eq(
        [
          {
            id: "#{first.id}-#{last.id}",
            before_change_id: last.id,
            after_change_id: first.id,
            raw: post.raw,
            html: "<p>Middle content.</p><p>Last content.</p>",
          },
        ],
      )
    end

    it "retains exact source intervals but omits all rendered context when any hunk exceeds a cooking budget" do
      post.update_columns(
        raw: "Leading.\n\nFirst original.\n\nBetween.\n\nSecond original.\n\nTrailing.",
      )
      suggestion = create_suggestion(raw: post.raw.gsub("original", "updated"))
      cooked_inputs = []
      allow_any_instance_of(Post).to receive(:cook).and_wrap_original do |method, raw, options|
        cooked_inputs << raw
        method.call(raw, options)
      end
      previews = []

      stub_const(described_class, :MAX_CANDIDATE_COOKS, 1) do
        previews << described_class.call(suggestion)
      end
      stub_const(described_class, :MAX_RAW_BYTES, 0) do
        previews << described_class.call(suggestion)
      end

      expect(previews.first[:changes].map { |change| change[:available] }).to eq([true, false])
      expect(previews.last[:changes].map { |change| change[:available] }).to eq([false, false])
      previews.each do |preview|
        expect(preview[:gaps].map { |gap| gap[:raw] }).to eq(
          ["Leading.\n\n", "\nBetween.\n\n", "\nTrailing."],
        )
        expect(preview[:gaps].map { |gap| gap.key?(:html) }).to eq([false, false, false])
      end
      expect(cooked_inputs.size).to eq(2)
    end

    it "omits rendered context everywhere when a distant hunk has multiple changed block runs" do
      old_url = "https://example.com/old"
      new_url = "https://example.com/new"
      post.update_columns(
        raw:
          "Leading context.\n\nOriginal sentence.\n\n[First link][target]\n\nMiddle context.\n\n[Last link][target]\n\n[target]: #{old_url}\n\nTrailing context.",
      )
      suggestion =
        create_suggestion(raw: post.raw.sub("Original", "Updated").sub(old_url) { new_url })

      preview = described_class.call(suggestion)

      expect(preview[:changes].map { |change| change[:available] }).to eq([true, true])
      expect(
        Nokogiri::HTML5
          .fragment(preview[:changes].last[:inline])
          .css(".suggested-edit-preview__gap")
          .size,
      ).to eq(1)
      expect(preview[:gaps].size).to eq(3)
      expect(preview[:gaps].map { |gap| gap.key?(:html) }).to eq([false, false, false])
      expect(preview[:gaps].first[:raw]).to eq("Leading context.\n\n")
      expect(preview[:gaps].last[:raw]).to eq("\nTrailing context.")
    end

    it "omits rendered context for non-monotonic coverage caused by repeated base blocks" do
      post.update_columns(raw: "Leading.\n\nRepeat.\n\nRepeat.\n\nRepeat.\n\nTrailing.")
      suggestion =
        Fabricate(
          :suggested_edit,
          post: post,
          user: suggester,
          base_post_version: post.version,
          raw_suggestion: "Leading.\n\nRepeat.\n\nInserted.\n\nRepeat.\n\nTrailing.",
        )
      Fabricate(
        :suggested_edit_change,
        suggested_edit: suggestion,
        position: 0,
        start_offset: "Leading.\n\n".length,
        before_text: "Repeat.\n\n",
        after_text: "",
      )
      Fabricate(
        :suggested_edit_change,
        suggested_edit: suggestion,
        position: 1,
        start_offset: "Leading.\n\nRepeat.\n\nRepeat.\n\n".length,
        before_text: "",
        after_text: "Inserted.\n\n",
      )

      preview = described_class.call(suggestion)

      expect(preview[:changes].map { |change| change[:available] }).to eq([true, true])
      expect(
        preview[:changes].map do |change|
          Nokogiri::HTML5.fragment(change[:inline]).css(".suggested-edit-preview__gap").size
        end,
      ).to eq([0, 0])
      expect(preview[:gaps].map { |gap| gap[:raw] }).to eq(
        ["Leading.\n\n", "Repeat.\n\n", "Repeat.\n\nTrailing."],
      )
      expect(preview[:gaps].map { |gap| gap.key?(:html) }).to eq([false, false, false])
    end
  end

  describe "full post" do
    def full_post_for(before, after)
      post.update_columns(raw: before)
      described_class.call(create_suggestion(raw: after))[:full_post]
    end

    def document(full_post)
      Nokogiri::HTML5.fragment(full_post[:html])
    end

    def variant(full_post, index, name)
      document(full_post).css(
        "[data-suggested-edit-item='#{index}'][data-suggested-edit-variant='#{name}']",
      )
    end

    # What the post looks like once every item shows the given variant.
    def blocks_as(full_post, name)
      fragment = document(full_post)
      fragment
        .css("[data-suggested-edit-variant]")
        .each do |node|
          next node.remove if node["data-suggested-edit-variant"] != name
          node.remove_attribute("data-suggested-edit-item")
          node.remove_attribute("data-suggested-edit-variant")
        end
      normalized_blocks(fragment)
    end

    def normalized_blocks(fragment)
      fragment.element_children.map { |node| node.to_html.gsub(/\s+/, " ").gsub("> <", "><") }
    end

    def cooked_blocks(raw)
      normalized_blocks(Nokogiri::HTML5.fragment(post.cook(raw, topic_id: post.topic_id)))
    end

    it "shows the post once and marks only what changed" do
      full_post = full_post_for(post.raw, suggested_raw)
      change_id = SuggestedEdit.sole.edit_changes.sole.id

      expect(full_post[:items]).to eq(
        [{ change_ids: [change_id], kind: "changed", excerpt: "Updated sentence here." }],
      )
      unmarked =
        document(full_post).element_children.reject { |node| node["data-suggested-edit-item"] }
      expect(unmarked.map(&:to_html)).to eq(["<p>Intro paragraph.</p>", "<p>Outro paragraph.</p>"])
      diff = variant(full_post, 0, "diff").sole
      expect(diff.css("del").map { |node| node.text.strip }).to eq(["Original"])
      expect(diff.css("ins").map { |node| node.text.strip }).to eq(["Updated"])
      expect(variant(full_post, 0, "before").sole.inner_html).to eq("Original sentence here.")
      expect(variant(full_post, 0, "after").sole.inner_html).to eq("Updated sentence here.")
    end

    it "keeps changes to separate list items separate" do
      full_post =
        full_post_for(
          "Before.\n\n- one\n- two\n- three\n- four\n- five\n\nEnd.",
          "Before.\n\n- one\n- second\n- three\n- fourth\n- five\n- six\n\nEnd.",
        )

      expect(full_post[:items].map { |item| item.values_at(:kind, :excerpt) }).to eq(
        [%w[changed second], %w[changed fourth], %w[added six]],
      )
      expect(document(full_post).css("ul").size).to eq(1)
      expect(variant(full_post, 0, "diff").sole.name).to eq("li")
      expect(document(full_post).css("ul > li:not([data-suggested-edit-item])").map(&:text)).to eq(
        %w[one three five],
      )
    end

    it "locates a change to a list inside a quote" do
      full_post =
        full_post_for(
          "[quote]\nKept.\n\n- one\n- two\n[/quote]\n\n> Kept.\n>\n> - one\n> - two",
          "[quote]\nKept.\n\n- one\n- two\n[/quote]\n\n> Kept.\n>\n> - one\n> - second",
        )

      node = variant(full_post, 0, "diff").sole
      expect(node.name).to eq("li")
      expect(node.parent.parent.name).to eq("blockquote")
    end

    it "shows changes to the same block as one item" do
      suggestion =
        begin
          post.update_columns(raw: "Kept.\n\nFirst line\nkept line\nlast line\n\nOther.")
          create_suggestion(raw: "Kept.\n\nNew first line\nkept line\nnew last line\n\nAnother.")
        end
      ids = suggestion.edit_changes.map(&:id)
      expect(ids.size).to eq(3)

      full_post = described_class.call(suggestion)[:full_post]

      expect(full_post[:items].map { |item| item[:change_ids] }).to eq([ids.first(2), [ids.last]])
      expect(variant(full_post, 0, "after").text).to include("New first line", "new last line")
    end

    it "shows a paragraph replaced by a table as one item with whole blocks" do
      full_post =
        full_post_for(
          "Kept.\n\nBlue means a reply.\n\nEnd.",
          "Kept.\n\nWhat it means:\n\n| Colour | Meaning |\n|--|--|\n| Blue | A reply |\n\nEnd.",
        )

      expect(full_post[:items].size).to eq(1)
      expect(variant(full_post, 0, "diff").map { |node| node["class"].split.last }).to eq(
        %w[diff-del diff-ins diff-ins],
      )
      expect(variant(full_post, 0, "before").map(&:text)).to eq(["Blue means a reply."])
      expect(variant(full_post, 0, "after").css("td").map(&:text)).to eq(["Blue", "A reply"])
    end

    it "describes added and removed blocks" do
      full_post = full_post_for("One.\n\nTwo.\n\nThree.\n\nEnd.", "One.\n\nThree.\n\nFour.\n\nEnd.")

      expect(full_post[:items].map { |item| item.values_at(:kind, :excerpt) }).to eq(
        [%w[removed Two.], %w[added Four.]],
      )
      expect(variant(full_post, 0, "after")).to be_empty
      expect(variant(full_post, 1, "before")).to be_empty
    end

    it "marks a changed image and describes it by its alternative text" do
      full_post =
        full_post_for(
          "Look:\n\n![old lake](https://example.com/old.png)\n\nEnd.",
          "Look:\n\n![new lake](https://example.com/new.png)\n\nEnd.",
        )

      expect(full_post[:items].sole).to include(kind: "changed", excerpt: "new lake")
      expect(variant(full_post, 0, "diff").css("img.diff-del").sole["src"]).to end_with("old.png")
      expect(variant(full_post, 0, "diff").css("img.diff-ins").sole["src"]).to end_with("new.png")
    end

    it "shows exactly what is saved when everything is accepted or rejected" do
      before = <<~MD
        ## Title

        Intro with <ins>real</ins> and <del>published</del> marks.

        - one
        - two
          - nested
        - three

        > Quoted text

        1. first
        2. second

        ```
        code
        ```

        Gone.
      MD
      after = <<~MD
        ## New title

        Intro with <ins>true</ins> and <del>published</del> marks.

        - one
        - second
          - deeper
        - three
        - four

        > Quoted words

        1. first
        2. last

        ```
        more code
        ```
      MD

      full_post = full_post_for(before.strip, after.strip)

      expect(blocks_as(full_post, "before")).to eq(cooked_blocks(before.strip))
      expect(blocks_as(full_post, "after")).to eq(cooked_blocks(after.strip))
    end

    it "strips marker attributes written in the post" do
      forged = '<div data-suggested-edit-item="0" data-suggested-edit-variant="after">Forged</div>'
      PrettyText
        .stubs(:cook)
        .with { true }
        .returns("#{forged}<p>One</p>")
        .then
        .returns("#{forged}<p>Two</p>")

      full_post = described_class.call(create_suggestion)[:full_post]

      expect(document(full_post).at_css("div").attributes).to be_empty
      expect(full_post[:items].size).to eq(1)
    end

    it "puts a change without a visible difference at the end with its source" do
      full_post = full_post_for("One.\n\nTwo.\n\nThree.", "One.\n\n\nTwo.\n\nThird.")

      expect(full_post[:items].size).to eq(2)
      node = document(full_post).element_children.last
      expect(node["data-suggested-edit-item"]).to eq("1")
      expect(node["data-suggested-edit-variant"]).to eq("diff")
      expect(node.text).to include(I18n.t("discourse_suggested_edits.full_post.no_visible_change"))
    end

    it "keeps changes that are too complex to place, with the text they would save" do
      stub_const(described_class, "MAX_CANDIDATE_COOKS", 1) do
        full_post = full_post_for("One.\n\nTwo.\n\nThree.", "First.\n\nTwo.\n\n<b>Third</b>.")

        expect(full_post[:items].size).to eq(2)
        expect(variant(full_post, 1, "diff").text).to include(
          I18n.t("discourse_suggested_edits.full_post.too_complex"),
        )
        expect(variant(full_post, 1, "after").css("pre").text).to eq("<b>Third</b>.")
      end
    end

    it "is left out when nothing can be placed" do
      stub_const(described_class, "MAX_CANDIDATE_COOKS", 0) do
        expect(described_class.call(create_suggestion)).not_to have_key(:full_post)
      end
    end

    it "cooks once for the post, each change and each merged item" do
      post.update_columns(raw: "First line\nkept line\nlast line\n\nOther.")
      suggestion = create_suggestion(raw: "New line\nkept line\nnew last\n\nAnother.")
      PrettyText.expects(:cook).times(5).returns("<p>One</p>", "<p>Two</p>")

      described_class.call(suggestion)
    end
  end
end
