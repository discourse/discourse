# frozen_string_literal: true

require "discourse_diff"

RSpec.describe DiscourseDiff do
  it "does not lead to XSS" do
    a = "<test>start</test>"
    b = "<test>end</test>"
    prev = "<div>#{CGI.escapeHTML(a)}</div>"
    cur = "<div>#{CGI.escapeHTML(b)}</div>"

    diff = DiscourseDiff.new(prev, cur)
    expect(diff.inline_html).not_to match(%r{</?test>})
    expect(diff.side_by_side_html).not_to match(%r{</?test>})
  end

  describe "inline_markdown" do
    it "preserves source whitespace and escapes HTML" do
      source = "\n  <script>alert('hello')</script>\n\n\tcode & text\n"
      fragment = Nokogiri::HTML5.fragment(DiscourseDiff.new(source, source).inline_markdown)

      expect(fragment.css("script")).to be_empty
      expect(fragment.at_css(".raw-diff").text).to eq(source)
      expect(fragment.css("ins, del")).to be_empty
    end

    it "shows removed lines before their replacements" do
      fragment =
        Nokogiri::HTML5.fragment(DiscourseDiff.new("same\nold\n", "same\nnew\n").inline_markdown)

      expect(fragment.css("del").text).to eq("old\n")
      expect(fragment.css("ins").text).to eq("new\n")
      expect(fragment.css(".raw-diff > *").map(&:text)).to eq(["same\n", "old\n", "new\n"])
    end

    it "highlights the same edited words in both layouts across multiple lines" do
      diff = DiscourseDiff.new("Meet **Saturday**\nBring coffee", "Meet **Sunday**\nBring tea")
      unified = Nokogiri::HTML5.fragment(diff.inline_markdown)
      split = Nokogiri::HTML5.fragment(diff.side_by_side_markdown)

      expect(unified.css("del > span").map(&:text)).to eq(%w[Saturday coffee])
      expect(unified.css("ins > span").map(&:text)).to eq(%w[Sunday tea])
      expect(split.css("del").map(&:text)).to eq(unified.css("del > span").map(&:text))
      expect(split.css("ins").map(&:text)).to eq(unified.css("ins > span").map(&:text))
    end

    it "keeps escaped characters intact when highlighting a replacement" do
      diff = DiscourseDiff.new("a < b", "a > b")
      unified = Nokogiri::HTML5.fragment(diff.inline_markdown)

      expect(unified.css("del > span").text).to eq("<")
      expect(unified.css("ins > span").text).to eq(">")
    end

    it "keeps multiline highlights inside their lines and source HTML escaped" do
      diff = DiscourseDiff.new("old\ntext", "<script>\nalert(1)</script>")
      unified = Nokogiri::HTML5.fragment(diff.inline_markdown)

      expect(unified.css("script")).to be_empty
      expect(unified.css(".raw-diff > ins").map(&:text)).to eq(["<script>\n", "alert(1)</script>"])
      expect(unified.css("ins > span").map(&:text)).to eq(%w[<script> alert(1)</script>])
    end

    it "keeps long stretches of unchanged source in a single block" do
      unchanged = "first\n" + "\n" * 10_000 + "last\n"
      fragment =
        Nokogiri::HTML5.fragment(
          DiscourseDiff.new(unchanged + "old", unchanged + "new").inline_markdown,
        )

      expect(fragment.css(".raw-diff > span").map(&:text)).to eq([unchanged])
    end

    it "handles empty sources and a changed trailing newline" do
      expect(DiscourseDiff.new("", "").inline_markdown).to eq('<div class="raw-diff"></div>')
      fragment = Nokogiri::HTML5.fragment(DiscourseDiff.new("line", "line\n").inline_markdown)
      expect(fragment.css("del").text).to eq("line")
      expect(fragment.css("ins").text).to eq("line\n")
    end

    it "keeps blank lines attached to the changed line without a marker per blank line" do
      source = "new heading" + "\n" * 1000
      fragment = Nokogiri::HTML5.fragment(DiscourseDiff.new("", source).inline_markdown)
      expect(fragment.css("ins").map(&:text)).to eq([source])
    end

    it "marks each line in a multi-line addition" do
      fragment = Nokogiri::HTML5.fragment(DiscourseDiff.new("", "first\nsecond\n").inline_markdown)

      expect(fragment.css("ins").map(&:text)).to eq(["first\n", "second\n"])
    end

    it "highlights whole added and removed lines like edited words" do
      fragment =
        Nokogiri::HTML5.fragment(DiscourseDiff.new("gone\nkept\n", "kept\nnew\n").inline_markdown)

      expect(fragment.css("del > span").map(&:text)).to eq(["gone"])
      expect(fragment.css("ins > span").map(&:text)).to eq(["new"])
    end
  end

  describe "inline_html" do
    it "returns an empty div when no content is diffed" do
      expect(DiscourseDiff.new("", "").inline_html).to eq("<div class=\"inline-diff\"></div>")
    end

    it "returns the diffed content when there is no difference" do
      before = after = "<p>this is a paragraph</p>"
      expect(DiscourseDiff.new(before, after).inline_html).to eq(
        "<div class=\"inline-diff\"><p>this is a paragraph</p></div>",
      )
    end

    it "adds <ins> tags around added text" do
      before = "<p>this is a paragraph</p>"
      after = "<p>this is a great paragraph</p>"
      expect(DiscourseDiff.new(before, after).inline_html).to eq(
        "<div class=\"inline-diff\"><p>this is a <ins>great </ins>paragraph</p></div>",
      )
    end

    it "adds <del> tags around removed text" do
      before = "<p>this is a great paragraph</p>"
      after = "<p>this is a paragraph</p>"
      expect(DiscourseDiff.new(before, after).inline_html).to eq(
        "<div class=\"inline-diff\"><p>this is a <del>great </del>paragraph</p></div>",
      )
    end

    it "adds .diff-ins class when a paragraph is added" do
      before = "<p>this is the first paragraph</p>"
      after = "<p>this is the first paragraph</p><p>this is the second paragraph</p>"
      expect(DiscourseDiff.new(before, after).inline_html).to eq(
        "<div class=\"inline-diff\"><p>this is the first paragraph</p><p class=\"diff-ins\">this is the second paragraph</p></div>",
      )
    end

    it "adds .diff-del class when a paragraph is removed" do
      before = "<p>this is the first paragraph</p><p>this is the second paragraph</p>"
      after = "<p>this is the second paragraph</p>"
      expect(DiscourseDiff.new(before, after).inline_html).to eq(
        "<div class=\"inline-diff\"><p class=\"diff-del\">this is the first paragraph</p><p>this is the second paragraph</p></div>",
      )
    end

    it "does not break diff on character references" do
      before = "<p>'</p>"
      after = "<p></p>"
      expect(DiscourseDiff.new(before, after).inline_html).to eq(
        "<div class=\"inline-diff\"><p><del>&#39;</del></p></div>",
      )
    end
  end

  describe "side_by_side_html" do
    it "returns two empty divs when no content is diffed" do
      expect(DiscourseDiff.new("", "").side_by_side_html).to eq(
        "<div class=\"revision-content --previous\"></div><div class=\"revision-content --current\"></div>",
      )
    end

    it "returns the diffed content on both sides when there is no difference" do
      before = after = "<p>this is a paragraph</p>"
      expect(DiscourseDiff.new(before, after).side_by_side_html).to eq(
        "<div class=\"revision-content --previous\"><p>this is a paragraph</p></div><div class=\"revision-content --current\"><p>this is a paragraph</p></div>",
      )
    end

    it "adds <ins> tags around added text on the right div" do
      before = "<p>this is a paragraph</p>"
      after = "<p>this is a great paragraph</p>"
      expect(DiscourseDiff.new(before, after).side_by_side_html).to eq(
        "<div class=\"revision-content --previous\"><p>this is a paragraph</p></div><div class=\"revision-content --current\"><p>this is a <ins>great </ins>paragraph</p></div>",
      )
    end

    it "adds <ins> and <del> tags on consecutive paragraphs" do
      before = "<p>this is one paragraph</p><p>here is yet another</p>"
      after = "<p>this is one great paragraph</p><p>here is another</p>"
      expect(DiscourseDiff.new(before, after).side_by_side_html).to eq(
        "<div class=\"revision-content --previous\"><p>this is one paragraph</p><p>here is <del>yet </del>another</p></div><div class=\"revision-content --current\"><p>this is one <ins>great </ins>paragraph</p><p>here is another</p></div>",
      )
    end

    it "adds <del> tags around removed text on the left div" do
      before = "<p>this is a great paragraph</p>"
      after = "<p>this is a paragraph</p>"
      expect(DiscourseDiff.new(before, after).side_by_side_html).to eq(
        "<div class=\"revision-content --previous\"><p>this is a <del>great </del>paragraph</p></div><div class=\"revision-content --current\"><p>this is a paragraph</p></div>",
      )
    end

    it "adds .diff-ins class when a paragraph is added" do
      before = "<p>this is the first paragraph</p>"
      after = "<p>this is the first paragraph</p><p>this is the second paragraph</p>"
      expect(DiscourseDiff.new(before, after).side_by_side_html).to eq(
        "<div class=\"revision-content --previous\"><p>this is the first paragraph</p></div><div class=\"revision-content --current\"><p>this is the first paragraph</p><p class=\"diff-ins\">this is the second paragraph</p></div>",
      )
    end

    it "adds .diff-del class when a paragraph is removed" do
      before = "<p>this is the first paragraph</p><p>this is the second paragraph</p>"
      after = "<p>this is the second paragraph</p>"
      expect(DiscourseDiff.new(before, after).side_by_side_html).to eq(
        "<div class=\"revision-content --previous\"><p class=\"diff-del\">this is the first paragraph</p><p>this is the second paragraph</p></div><div class=\"revision-content --current\"><p>this is the second paragraph</p></div>",
      )
    end

    it "does not break diff on character references" do
      before = "<p>'</p>"
      after = "<p></p>"
      expect(DiscourseDiff.new(before, after).side_by_side_html).to eq(
        "<div class=\"revision-content --previous\"><p><del>&#39;</del></p></div><div class=\"revision-content --current\"><p></p></div>",
      )
    end

    it "leaves formatting whitespace and closing tags undecorated" do
      before = "<p>a paragraph</p>"
      after = "<div class=\"grid\">\n  <span>a paragraph</span>\n</div>"
      expect(DiscourseDiff.new(before, after).side_by_side_html).to eq(
        "<div class=\"revision-content --previous\"><p class=\"diff-del\">a paragraph</p></div><div class=\"revision-content --current\"><div class=\"diff-ins grid\">\n  <span class=\"diff-ins\">a paragraph</span>\n</div></div>",
      )
    end

    it "still decorates whitespace inside text" do
      before = "<pre><code>foo\nbar</code></pre>"
      after = "<pre><code>foo\n  bar</code></pre>"
      expect(DiscourseDiff.new(before, after).side_by_side_html).to eq(
        "<div class=\"revision-content --previous\"><pre><code>foo\nbar</code></pre></div><div class=\"revision-content --current\"><pre><code>foo\n<ins> </ins><ins> </ins>bar</code></pre></div>",
      )
    end

    it "ignores a class= inside an attribute value" do
      before = "<p>x</p>"
      after = "<p><a title=\"class=foo\">bar</a></p>"
      expect(DiscourseDiff.new(before, after).side_by_side_html).to eq(
        "<div class=\"revision-content --previous\"><p><del>x</del></p></div><div class=\"revision-content --current\"><p><a title=\"class=foo\" class=\"diff-ins\"><ins>bar</ins></a></p></div>",
      )
    end

    it "adds the class to the outer tag of an added block" do
      before = "<p>keep</p>"
      after = "<p>keep</p><div><span class=\"foo\">new</span></div>"
      expect(DiscourseDiff.new(before, after).side_by_side_html).to eq(
        "<div class=\"revision-content --previous\"><p>keep</p></div><div class=\"revision-content --current\"><p>keep</p><div class=\"diff-ins\"><span class=\"foo\">new</span></div></div>",
      )
    end

    it "escapes attribute values" do
      before = "<p data-attr='Some \"quoted\" string'>x</p>"
      after = "<p data-attr='Some \"quoted\" string'>y</p>"
      expect(DiscourseDiff.new(before, after).side_by_side_html).to eq(
        "<div class=\"revision-content --previous\"><p data-attr=\"Some &quot;quoted&quot; string\"><del>x</del></p></div><div class=\"revision-content --current\"><p data-attr=\"Some &quot;quoted&quot; string\"><ins>y</ins></p></div>",
      )
    end

    it "keeps the diff class out of an attribute value of an added block" do
      before = "<p>keep</p>"
      after =
        "<p>keep</p><div data-x=\"z><div style='position:fixed;inset:0'>pwn</div>\">hello</div>"
      expect(DiscourseDiff.new(before, after).side_by_side_html).to eq(
        "<div class=\"revision-content --previous\"><p>keep</p></div><div class=\"revision-content --current\"><p>keep</p><div data-x=\"z&gt;&lt;div style='position:fixed;inset:0'&gt;pwn&lt;/div&gt;\" class=\"diff-ins\">hello</div></div>",
      )
    end

    it "merges the diff class into an existing class when an attribute value holds a chevron" do
      before = "<p>keep</p>"
      after =
        "<p>keep</p><div data-x=\"z><div style='position:fixed'>pwn</div>\" class=\"real\">hi</div>"
      expect(DiscourseDiff.new(before, after).side_by_side_html).to eq(
        "<div class=\"revision-content --previous\"><p>keep</p></div><div class=\"revision-content --current\"><p>keep</p><div data-x=\"z&gt;&lt;div style='position:fixed'&gt;pwn&lt;/div&gt;\" class=\"diff-ins real\">hi</div></div>",
      )
    end
  end

  describe "side_by_side_markdown" do
    it "returns an empty table when no content is diffed" do
      expect(DiscourseDiff.new("", "").side_by_side_markdown).to eq(
        "<table class=\"markdown\"></table>",
      )
    end

    it "properly escape html tags" do
      before = ""
      after = "<img src=\"//domain.com/image.png>\""
      expect(DiscourseDiff.new(before, after).side_by_side_markdown).to eq(
        "<table class=\"markdown\"><tr><td class=\"--previous\"></td><td class=\"--current diff-ins\">&lt;img src=&quot;//domain.com/image.png&gt;&quot;</td></tr></table>",
      )
    end

    it "returns the diffed content on both columns when there is no difference" do
      before = after = "this is a paragraph"
      expect(DiscourseDiff.new(before, after).side_by_side_markdown).to eq(
        "<table class=\"markdown\"><tr><td class=\"--previous\">this is a paragraph</td><td class=\"--current\">this is a paragraph</td></tr></table>",
      )
    end

    it "adds <ins> tags around added text on the second column" do
      before = "this is a paragraph"
      after = "this is a great paragraph"
      expect(DiscourseDiff.new(before, after).side_by_side_markdown).to eq(
        "<table class=\"markdown\"><tr><td class=\"--previous\">this is a paragraph</td><td class=\"--current\">this is a <ins>great </ins>paragraph</td></tr></table>",
      )
    end

    it "adds <del> tags around removed text on the first column" do
      before = "this is a great paragraph"
      after = "this is a paragraph"
      expect(DiscourseDiff.new(before, after).side_by_side_markdown).to eq(
        "<table class=\"markdown\"><tr><td class=\"--previous\">this is a <del>great </del>paragraph</td><td class=\"--current\">this is a paragraph</td></tr></table>",
      )
    end

    it "marks only the changed words when a line is edited" do
      before = "this is the first paragraph"
      after = "this is the first paragraph\nthis is the second paragraph"
      expect(DiscourseDiff.new(before, after).side_by_side_markdown).to eq(
        "<table class=\"markdown\"><tr><td class=\"--previous\">this is the first paragraph</td><td class=\"--current\">this is the first paragraph<ins>\nthis is the second paragraph</ins></td></tr></table>",
      )
    end

    it "adds .diff-del class when a paragraph is removed" do
      before = "this is the first paragraph\nthis is the second paragraph"
      after = "this is the second paragraph"
      expect(DiscourseDiff.new(before, after).side_by_side_markdown).to eq(
        "<table class=\"markdown\"><tr><td class=\"--previous diff-del\">this is the first paragraph\n</td><td class=\"--current\"></td></tr><tr><td class=\"--previous\">this is the second paragraph</td><td class=\"--current\">this is the second paragraph</td></tr></table>",
      )
    end
  end

  describe "comparison budget" do
    let(:before_html) { "<p>a b c d</p><p>same</p><p>e f g h</p>" }
    let(:after_html) { "<p>i j k l</p><p>same</p><p>m n o p</p>" }

    it "limits the total work across changed HTML blocks" do
      stub_const(ONPDiff, :MAX_COMPARISON_BUDGET, 40) do
        expect { DiscourseDiff.new(before_html, after_html).inline_html }.to raise_error(
          ONPDiff::DiffLimitExceeded,
        )
      end
    end

    it "limits the total work across changed Markdown lines" do
      before = "a b c d\nsame\ne f g h"
      after = "i j k l\nsame\nm n o p"

      stub_const(ONPDiff, :MAX_COMPARISON_BUDGET, 40) do
        expect { DiscourseDiff.new(before, after).side_by_side_markdown }.to raise_error(
          ONPDiff::DiffLimitExceeded,
        )
      end
    end

    it "counts HTML blocks once when rendering both layouts" do
      stub_const(ONPDiff, :MAX_COMPARISON_BUDGET, 60) do
        diff = DiscourseDiff.new(before_html, after_html)

        expect(diff.inline_html).to include("<ins>")
        expect(diff.side_by_side_html).to include("<ins>")
      end
    end
  end

  describe "side_by_side_markdown tokenization" do
    it "groups word characters with trailing spaces/tabs while splitting leading spaces and symbols" do
      before = "  configure `redis_1`   \tand **yjit**!\nsecond line"
      after = "  configure `redis_2`   \tand **ruby_yjit**?\nsecond line"

      expect(DiscourseDiff.new(before, after).side_by_side_markdown).to eq(
        "<table class=\"markdown\"><tr><td class=\"--previous\">  configure `<del>redis_1</del>`   \tand **<del>yjit</del>**<del>!</del>\n</td><td class=\"--current\">  configure `<ins>redis_2</ins>`   \tand **<ins>ruby_yjit</ins>**<ins>?</ins>\n</td></tr><tr><td class=\"--previous\">second line</td><td class=\"--current\">second line</td></tr></table>",
      )
    end
  end
end
