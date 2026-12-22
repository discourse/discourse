# frozen_string_literal: true

require "html_prettify"

RSpec.describe HtmlPrettify do
  def t(source, expected)
    expect(HtmlPrettify.render(source)).to eq(expected)
  end

  it "correctly prettifies html" do
    t "<p>All's well!</p>", "<p>All&rsquo;s well!</p>"
    t "<p>Eatin' Lunch'.</p>", "<p>Eatin&rsquo; Lunch&rsquo;.</p>"
    t "<p>a 1/4. is a fraction but not 1/4/2000</p>",
      "<p>a &frac14;. is a fraction but not 1/4/2000</p>"
    t "<p>Well that'll be the day</p>", "<p>Well that&rsquo;ll be the day</p>"
    t %(<p>"Quoted text"</p>), "<p>&ldquo;Quoted text&rdquo;</p>"
    t "<p>I've been meaning to tell you ..</p>", "<p>I&rsquo;ve been meaning to tell you ..</p>"
    t "<p>single `backticks` in HTML should be preserved</p>",
      "<p>single `backticks` in HTML should be preserved</p>"
    t "<p>double hyphen -- ndash --- mdash</p>", "<p>double hyphen &ndash; ndash &mdash; mdash</p>"
    t "a long time ago...", "a long time ago&hellip;"
    t "is 'this a mistake'?", "is &lsquo;this a mistake&rsquo;?"
    t ERB::Util.html_escape("'that went well'"), "&lsquo;that went well&rsquo;"
    t '"that went well"', "&ldquo;that went well&rdquo;"
    t ERB::Util.html_escape('"that went well"'), "&ldquo;that went well&rdquo;"

    t 'src="test.png"&gt; yay', "src=&ldquo;test.png&rdquo;&gt; yay"

    t '\\\\mnt\\c', "\\\\mnt\\c"

    t ERB::Util.html_escape('<img src="test.png"> yay'),
      "&lt;img src=&ldquo;test.png&rdquo;&gt; yay"
  end

  it "preserves code/pre sections, single-character quote context, and plain titles" do
    t "", ""
    t "Plain ASCII title without punctuation", "Plain ASCII title without punctuation"
    t "<p><code>'raw' -- 1/2</code> and \"smart\"</p>",
      "<p><code>'raw' -- 1/2</code> and &ldquo;smart&rdquo;</p>"
    t "<b>'</b>Hello<b>'</b>", "<b>&lsquo;</b>Hello<b>&rsquo;</b>"
    t "``backticks'' and the '80s . . .", "&ldquo;backticks&rdquo; and the &rsquo;80s &hellip;"
  end

  it "supports custom entities and non-default options without expanding backreferences" do
    custom_entities = {
      single_left_quote: '<\1>',
      single_right_quote: '<\&>',
      double_left_quote: '[\1]',
      double_right_quote: '[\&]',
      en_dash: '(en-\&)',
      em_dash: '(em-\1)',
      ellipsis: '(dots-\&)',
    }

    html = HtmlPrettify.new(%q(<p>'hi' "there" -- --- ... '80s</p>), [2], custom_entities).to_html
    expect(html).to eq('<p><\1>hi<\&> [\1]there[\&] (en-\&) (em-\1) (dots-\&) <\&>80s</p>')

    expect(HtmlPrettify.new("a -- b --- c", [:oldschool]).to_html).to eq("a &ndash; b &mdash; c")
    expect(HtmlPrettify.new("a -- b --- c", [:inverted]).to_html).to eq("a &mdash; b &ndash; c")
    expect(HtmlPrettify.new("`single' ``double''", [:allbackticks]).to_html).to eq(
      "&lsquo;single&rsquo; &ldquo;double&rdquo;",
    )
    expect(HtmlPrettify.new("&ldquo;hi&rdquo; &mdash; &hellip;", [-1]).to_html).to eq('"hi" -- ...')
  end
end
