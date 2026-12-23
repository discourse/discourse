# frozen_string_literal: true

describe "Admin Watched Words" do
  with_select_controls(false)

  fab!(:current_user, :admin)

  before { sign_in(current_user) }

  let(:ww_page) { PageObjects::Pages::AdminWatchedWords.new }

  # parity: watched-words.happy-path
  it "correctly saves watched words" do
    ww_page.visit
    ww_page.add_word "foo"

    expect(ww_page).to have_word

    ww_page.visit

    expect(ww_page).to have_word
  end

  # parity: watched-words.add.length-error
  it "shows error when character limit is exceeded" do
    ww_page.visit
    ww_page.add_word "a" * 101

    expect(ww_page).to have_error("Word is too long (maximum is 100 characters)")
  end

  # parity: watched-words.replace.html-option
  it "shows the 'outputs HTML' option when action=replace" do
    ww_page.visit
    expect(ww_page).not_to have_text(I18n.t("admin_js.admin.watched_words.form.html_description"))

    ww_page.visit(action: "replace")
    expect(ww_page).to have_text(I18n.t("admin_js.admin.watched_words.form.html_description"))
  end

  # parity: watched-words.tag
  it "creates a watched word with the tag action type" do
    Fabricate(:tag, name: "greeting")

    ww_page.visit(action: "tag")
    ww_page.add_word_with_tag("hello", "greeting")

    expect(ww_page).to have_word

    watched_word = WatchedWord.find_by(word: "hello")
    expect(watched_word).to be_present
    expect(watched_word.action).to eq(WatchedWord.actions[:tag])
    expect(watched_word.replacement).to eq("greeting")
  end

  context "with the new select controls" do
    with_select_controls(true)

    # The "outputs HTML" example is left out here: it involves no select.
    it "saves a word and tagged words with the new select controls" do
      Fabricate(:tag, name: "greeting")

      ww_page.visit
      ww_page.add_word "foo"
      expect(ww_page).to have_word
      ww_page.visit
      expect(ww_page).to have_word

      ww_page.visit(action: "tag")
      expect(page).to have_css(".watched-word-input .d-select-tag")
      ww_page.add_word_with_tag("hello", "greeting")

      expect(ww_page).to have_word
      watched_word = WatchedWord.find_by(word: "hello")
      expect(watched_word).to be_present
      expect(watched_word.action).to eq(WatchedWord.actions[:tag])
      expect(watched_word.replacement).to eq("greeting")

      tag_chooser = PageObjects::Components::UiKit::DSelect.at(".watched-word-input .d-select-tag")
      ww_page.enter_word("world")

      tag_chooser.search("brand-new")
      tag_chooser.select_by_name("brand-new")
      tag_chooser.close

      expect(tag_chooser).to have_name("brand-new")

      find(".watched-words-detail .btn-primary").click

      try_until_success do
        expect(WatchedWord.find_by(word: "world")&.replacement).to eq("brand-new")
      end
    end
  end
end
