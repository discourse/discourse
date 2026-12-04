# frozen_string_literal: true

RSpec.describe Jobs::Boards::RebakeCardNotes do
  subject(:execute) { described_class.new.execute({}) }

  fab!(:card) { Fabricate(:boards_card, notes: "Some **bold** notes") }

  before { enable_current_plugin }

  it "rebakes unversioned and older notes without changing when the cards were updated" do
    card.update_columns(cooked_notes: nil, baked_version: nil, updated_at: 1.day.ago)
    older = Fabricate(:boards_card, notes: "Older notes")
    older.update_columns(cooked_notes: "<p>Stale</p>", baked_version: 0)
    older.board.update!(archived: true)

    expect { execute }.not_to change { card.reload.updated_at }

    expect(card).to have_attributes(
      cooked_notes: "<p>Some <strong>bold</strong> notes</p>",
      baked_version: Boards::Card::BAKED_VERSION,
    )
    expect(older.reload).to have_attributes(
      cooked_notes: "<p>Older notes</p>",
      baked_version: Boards::Card::BAKED_VERSION,
    )
  end

  it "leaves current and newer versions alone and skips cards without notes" do
    card.update_columns(cooked_notes: "<p>Current HTML</p>")
    newer = Fabricate(:boards_card, notes: "Newer notes")
    newer.update_columns(cooked_notes: "<p>Newer HTML</p>", baked_version: 2)
    blank = Fabricate(:boards_card)

    execute

    expect(card.reload.cooked_notes).to eq("<p>Current HTML</p>")
    expect(newer.reload).to have_attributes(cooked_notes: "<p>Newer HTML</p>", baked_version: 2)
    expect(blank.reload).to have_attributes(cooked_notes: nil, baked_version: nil)
  end

  it "prioritizes recently updated cards when the batch fills" do
    older = Fabricate(:boards_card, notes: "Older notes")
    older.update_columns(baked_version: nil, updated_at: 2.days.ago)
    card.update_columns(baked_version: nil, updated_at: 1.day.ago)

    stub_const(described_class, :BATCH_SIZE, 1) { execute }

    expect(card.reload.baked_version).to eq(Boards::Card::BAKED_VERSION)
    expect(older.reload.baked_version).to be_nil
  end

  it "backfills external link previews" do
    SiteSetting.enable_inline_onebox_on_all_domains = true
    url = "https://example.com/article"
    stub_request(:get, url).to_return(body: "<title>Article preview</title>")
    card.update!(notes: "Read #{url} here", notes_editor_id: Fabricate(:user).id)
    card.update_columns(cooked_notes: nil, baked_version: nil)

    execute

    link = Nokogiri::HTML5.fragment(card.reload.cooked_notes).at_css("a")
    expect([link["href"], link.text]).to eq([url, "Article preview"])
  end

  it "rebakes notes without fetching previews if the author is unknown or silenced" do
    SiteSetting.enable_inline_onebox_on_all_domains = true
    url = "https://example.com/article"
    request = stub_request(:get, url).to_return(body: "<title>Article preview</title>")
    card.update_columns(notes: "Read #{url} here", baked_version: nil)
    silenced_editor = Fabricate(:user, silenced_till: 1.day.from_now)
    other_card =
      Fabricate(:boards_card, notes: "Read #{url} here", notes_editor_id: silenced_editor.id)
    other_card.update_columns(baked_version: 0)

    execute

    expect(request).not_to have_been_requested
    [card, other_card].each do |rebaked_card|
      rebaked_card.reload
      expect(rebaked_card.baked_version).to eq(Boards::Card::BAKED_VERSION)
      expect(Nokogiri::HTML5.fragment(rebaked_card.cooked_notes).at_css("a").text).to eq(url)
    end
  end

  it "keeps an edit saved while a preview was being fetched" do
    SiteSetting.enable_inline_onebox_on_all_domains = true
    url = "https://example.com/article"
    card.update!(notes: "Read #{url} here", notes_editor_id: Fabricate(:user).id)
    card.update_columns(cooked_notes: nil, baked_version: nil)
    fetch =
      stub_request(:get, url).to_return do
        Boards::Card.find(card.id).update!(notes: "Edited notes")
        { body: "<title>Article preview</title>" }
      end

    execute

    expect(fetch).to have_been_requested.once
    expect(card.reload).to have_attributes(
      notes: "Edited notes",
      cooked_notes: "<p>Edited notes</p>",
      baked_version: Boards::Card::BAKED_VERSION,
    )
  end
end
