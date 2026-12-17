# frozen_string_literal: true

describe "Admin Watched Words" do
  fab!(:current_user, :admin)

  before { sign_in(current_user) }

  let(:ww_page) { PageObjects::Pages::AdminWatchedWords.new }

  it "correctly saves watched words" do
    ww_page.visit
    ww_page.add_word "foo"

    expect(ww_page).to have_word

    ww_page.visit

    expect(ww_page).to have_word
  end

  it "shows error when character limit is exceeded" do
    ww_page.visit
    ww_page.add_word "a" * 101

    expect(ww_page).to have_error("Word is too long (maximum is 100 characters)")
  end

  it "shows the 'outputs HTML' option when action=replace" do
    ww_page.visit
    expect(ww_page).not_to have_text(I18n.t("admin_js.admin.watched_words.form.html_description"))

    ww_page.visit(action: "replace")
    expect(ww_page).to have_text(I18n.t("admin_js.admin.watched_words.form.html_description"))
  end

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

  it "displays escaped CSV upload validation errors immediately after opening the page" do
    csv =
      file_from_contents(
        "validword,good,false\n<img src=x class=injected-probe>*one*two*three,bad,false\n",
        "words.csv",
      )

    ww_page.visit(action: "replace")
    ww_page.upload_csv(csv.path)

    expect(ww_page).to have_error(
      "<img src=x class=injected-probe>*one*two*three: Word has too many wildcards inside the word (maximum is 2)",
    )
    expect(page).to have_no_css(".dialog-container .dialog-body .injected-probe")
    expect(ww_page).to have_word
    expect(WatchedWord.where(word: "validword", action: WatchedWord.actions[:replace])).to exist
  end
end
