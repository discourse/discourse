# frozen_string_literal: true

describe DiscourseAi::Translation::MarkupValidator do
  def issues(source, translation)
    described_class.issues(source, translation)
  end

  it "accepts a translation that only changes prose" do
    source = <<~RAW
      Look at ![my cat|690x388](upload://abc123.jpeg) and <img src="https://example.com/dog.png" alt="dog">

      [quote="alice, post:3, topic:42"]
      How do I start?
      [/quote]

      [details=Read more]
      See https://example.com/docs, or [the guide](https://example.com/guide).
      [/details]

      ```ruby
      puts "hello" # say hello
      ```
    RAW
    translation = <<~RAW
      Schau dir ![meine Katze|690x388](upload://abc123.jpeg) und <img src="https://example.com/dog.png" alt="Hund"> an

      [quote="alice, post:3, topic:42"]
      Wie fange ich an?
      [/quote]

      [details=Mehr lesen]
      Siehe [die Anleitung](https://example.com/guide) oder https://example.com/docs.
      [/details]

      ```ruby
      puts "hello" # sag hallo
      ```
    RAW

    expect(issues(source, translation)).to eq([])
  end

  it "reports missing, altered, and duplicated images" do
    source = "![a](upload://one.png) ![b](upload://two.png) <img src='/images/three.png'>"
    translation = "![a](upload://one.png) ![a](upload://one.png) ![b](upload://zwei.png)"

    expect(issues(source, translation)).to contain_exactly(
      "image upload://one.png: expected 1, found 2",
      "image upload://two.png: expected 1, found 0",
      "image /images/three.png: expected 1, found 0",
      "image upload://zwei.png: expected 0, found 1",
    )
  end

  it "reports changed links and attachments" do
    source = "Read https://en.wikipedia.org/wiki/Cat and [notes.pdf|attachment](upload://abc.pdf)."
    translation = "Lies https://de.wikipedia.org/wiki/Katze und notes.pdf."

    expect(issues(source, translation)).to contain_exactly(
      "link https://en.wikipedia.org/wiki/Cat: expected 1, found 0",
      "link upload://abc.pdf: expected 1, found 0",
      "link https://de.wikipedia.org/wiki/Katze: expected 0, found 1",
    )
  end

  it "ends links where text without spaces resumes" do
    source = "See https://example.com/docs for details."
    translation = "詳細はhttps://example.com/docsをご覧ください。"

    expect(issues(source, translation)).to eq([])
  end

  it "reports unbalanced and renamed BBCode tags" do
    source = "[details=Summary]\nhidden\n[/details]\n\n[spoiler]secret[/spoiler]"
    translation = "[détails=Résumé]\ncaché\n[/details]\n\n[spoiler]secret"

    expect(issues(source, translation)).to contain_exactly(
      "BBCode tag [details]: expected 1, found 0",
      "BBCode tag [/spoiler]: expected 1, found 0",
    )
  end

  it "requires quote and date attributes to be copied verbatim" do
    source = "[quote=\"alice, post:3, topic:42\"]\nhi\n[/quote]\n[date=2026-01-02 timezone=\"UTC\"]"
    translation = "[quote=\"Alicia, post:3, topic:42\"]\nhola\n[/quote]\n[date=2026-02-01]"

    expect(issues(source, translation)).to contain_exactly(
      "BBCode tag [quote=\"alice, post:3, topic:42\"]: expected 1, found 0",
      "BBCode tag [quote=\"Alicia, post:3, topic:42\"]: expected 0, found 1",
      "BBCode tag [date=2026-01-02 timezone=\"UTC\"]: expected 1, found 0",
      "BBCode tag [date=2026-02-01]: expected 0, found 1",
    )
  end

  it "ignores bracketed prose and Markdown links that look like BBCode" do
    source = "- [x] done [note] see [quote](https://example.com/q) [1]"
    translation = "- [x] fertig [Hinweis] siehe [Zitat](https://example.com/q) [1]"

    expect(issues(source, translation)).to eq([])
  end

  it "reports a different number of code fences" do
    source = "Before\n\n```\ncode\n```\n\n~~~\nmore\n~~~"
    translation = "Davor\n\n```\ncode\n```\n\nmore"

    expect(issues(source, translation)).to eq(["code block fence ```: expected 4, found 2"])
  end

  it "compares chunks that start or end inside a block" do
    source = "tail of a quote\n[/quote]\n\n[details=More]\nhead of details"
    translation = "Ende eines Zitats\n[/quote]\n\n[details=Mehr]\nAnfang der Details"

    expect(issues(source, translation)).to eq([])
    expect(issues(source, "Ende eines Zitats\n\n[details=Mehr]\nAnfang")).to eq(
      ["BBCode tag [/quote]: expected 1, found 0"],
    )
  end

  it "treats a blank translation as missing everything" do
    expect(issues("![a](upload://one.png)", nil)).to eq(
      ["image upload://one.png: expected 1, found 0"],
    )
  end
end
