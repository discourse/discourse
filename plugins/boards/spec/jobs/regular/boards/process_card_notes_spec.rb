# frozen_string_literal: true

RSpec.describe Jobs::Boards::ProcessCardNotes do
  subject(:execute) do
    described_class.new.execute(
      card_id: card.id,
      user_id: editor.id,
      notes_digest: card.notes_digest,
    )
  end

  fab!(:editor, :user)
  fab!(:silenced_editor) { Fabricate(:user, silenced_till: 1.day.from_now) }
  fab!(:card) do
    Fabricate(:boards_card, notes: "https://example.com/article", notes_editor_id: editor.id)
  end

  let(:onebox_html) { "<aside class=\"onebox\">Article preview</aside>" }

  before { enable_current_plugin }

  def save_notes(notes, author: editor)
    card.update!(notes:, notes_editor_id: author.id)
  end

  it "replaces onebox links with their previews without changing the card timestamp" do
    Oneboxer.stubs(:onebox).returns(onebox_html)

    expect { execute }.not_to change { card.reload.updated_at }
    expect(card.cooked_notes).to include("Article preview")
  end

  it "resolves oneboxes as an anonymous user" do
    Oneboxer
      .expects(:onebox)
      .with("https://example.com/article", has_entry(user_id: nil))
      .returns(onebox_html)

    execute
  end

  context "with links to this site" do
    fab!(:topic) { Fabricate(:topic_with_op, title: "A public topic about kittens") }

    it "leaves full previews as plain links" do
      save_notes(topic.url)

      execute

      expect(card.reload.cooked_notes).not_to include("aside")
      expect(card.cooked_notes).not_to include(topic.title)
    end

    it "leaves inline previews as plain links" do
      save_notes("See #{topic.url} for details")

      execute

      expect(card.reload.cooked_notes).not_to include(topic.title)
    end

    it "never fetches them, whatever the path or hostname case" do
      Oneboxer.expects(:onebox).never
      InlineOneboxer.expects(:lookup).never
      unrouted = "#{Discourse.base_url}/not-a-real-route"
      uppercase = topic.url.sub(Discourse.current_hostname, Discourse.current_hostname.upcase)
      save_notes("#{unrouted}\n\n#{uppercase}\n\nSee #{topic.url} here")

      execute
    end
  end

  context "with redirects to this site" do
    fab!(:topic) { Fabricate(:topic_with_op, title: "A public topic about kittens") }

    let(:url) { "https://example.com/short" }

    before do
      SiteSetting.block_onebox_on_redirect = false
      SiteSetting.enable_inline_onebox_on_all_domains = true
      %i[head get].each do |method|
        stub_request(method, url).to_return(status: 302, headers: { "Location" => topic.url })
      end
    end

    it "keeps the original full link even when the unrestricted cache has a preview" do
      Discourse.cache.write(
        Oneboxer.onebox_cache_key(url),
        { onebox: "<aside class='onebox'>#{topic.title}</aside>" },
      )
      save_notes(url)

      execute

      link = Nokogiri::HTML5.fragment(card.reload.cooked_notes).at_css("p > a")
      expect([link["href"], link.text, link["class"]]).to eq([url, url, nil])
    end

    it "keeps the original inline link even when the unrestricted cache has a title" do
      stub_request(:get, topic.url).to_return(body: "<title>#{topic.title}</title>")
      expect(InlineOneboxer.lookup(url)[:title]).to eq(topic.title)
      save_notes("See #{url} here")

      execute

      link = Nokogiri::HTML5.fragment(card.reload.cooked_notes).at_css("p > a")
      expect([link["href"], link.text, link["class"]]).to eq([url, url, nil])
    end
  end

  it "keeps verified external inline titles available from cache" do
    SiteSetting.enable_inline_onebox_on_all_domains = true
    url = "https://example.com/short"
    destination = "https://example.com/article"
    stub_request(:get, url).to_return(status: 302, headers: { "Location" => destination })
    fetch = stub_request(:get, destination).to_return(body: "<title>External article</title>")
    save_notes("See #{url} here")

    execute

    expect(card.reload.cooked_notes).to include("External article")
    save_notes("Read #{url} here")
    described_class.new.execute(
      card_id: card.id,
      user_id: editor.id,
      notes_digest: card.notes_digest,
    )

    expect(card.reload.cooked_notes).to include("External article")
    expect(fetch).to have_been_requested.once
  end

  it "only previews the first few external links" do
    urls =
      (1..(Boards::CardNotesProcessor::MAX_PREVIEWS + 2)).map { |i| "https://example.com/#{i}" }
    save_notes(urls.join("\n\n"))
    Oneboxer.expects(:onebox).times(Boards::CardNotesProcessor::MAX_PREVIEWS).returns(onebox_html)

    execute

    expect(card.reload.cooked_notes.scan("Article preview").size).to eq(
      Boards::CardNotesProcessor::MAX_PREVIEWS,
    )
  end

  context "when the notes are edited while oneboxes are fetched" do
    it "keeps the newer notes" do
      Oneboxer
        .stubs(:onebox)
        .with do
          save_notes("Newer notes")
          true
        end
        .returns(onebox_html)

      execute

      expect(card.reload.cooked_notes).to eq("<p>Newer notes</p>")
    end

    it "discards the preview when a silenced writer restores the same notes during the fetch" do
      original_notes = card.notes
      Oneboxer
        .expects(:onebox)
        .with do
          save_notes("Different notes")
          save_notes(original_notes, author: silenced_editor)
          true
        end
        .returns(onebox_html)

      expect { execute }.not_to change { card.reload.cooked_notes }
    end
  end

  context "when the editor is silenced" do
    before { editor.update!(silenced_till: 1.day.from_now) }

    it "leaves the links as they are" do
      Oneboxer.expects(:onebox).never
      InlineOneboxer.expects(:lookup).never
      save_notes("https://example.com/article\n\nSee https://example.com/other here")

      expect { execute }.not_to change { card.reload.cooked_notes }
    end
  end

  context "when the notes changed after the job was queued" do
    subject(:execute) do
      described_class.new.execute(card_id: card.id, user_id: editor.id, notes_digest: queued_digest)
    end

    let!(:queued_digest) { card.notes_digest }

    it "leaves the newer notes for their own job" do
      save_notes("https://example.com/newer")
      Oneboxer.expects(:onebox).never

      expect { execute }.not_to change { card.reload.cooked_notes }
    end

    it "skips the fetch when a silenced writer restores the same notes before the job starts" do
      original_notes = card.notes
      save_notes("Different notes")
      save_notes(original_notes, author: silenced_editor)
      Oneboxer.expects(:onebox).never

      expect { execute }.not_to change { card.reload.cooked_notes }
    end
  end

  context "when the board is archived" do
    before { card.board.update!(archived: true) }

    it "finishes the pending preview for the saved notes" do
      Oneboxer.stubs(:onebox).returns(onebox_html)

      execute

      expect(card.reload.cooked_notes).to include("Article preview")
    end
  end

  context "when the card has no notes" do
    before { save_notes(nil) }

    it "does nothing" do
      Oneboxer.expects(:onebox).never

      execute
    end
  end
end
